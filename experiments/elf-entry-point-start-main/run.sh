#!/usr/bin/env bash
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
WORK=$(mktemp -d)
if [ "${KEEP_BUILD:-0}" = "1" ]; then
    echo "build directory retained at exit: $WORK"
else
    trap 'rm -rf "$WORK"' EXIT
fi
cd "$WORK"

export LC_ALL=C

echo '===== environment ====='
date -u '+UTC %Y-%m-%d %H:%M:%S'
uname -s -m
gcc --version | sed -n '1p'
readelf --version | sed -n '1p'
ldd --version | sed -n '1p'
echo "randomize_va_space=$(cat /proc/sys/kernel/randomize_va_space)"

echo
echo '===== build ====='
echo '$ gcc -O0 -Wall -Wextra -fPIE -pie -Wl,--build-id=none main.c -o start-main.pie'
gcc -O0 -Wall -Wextra -fPIE -pie -Wl,--build-id=none "$ROOT/main.c" -o start-main.pie
echo '$ gcc -O0 -Wall -Wextra -fno-pie -no-pie -Wl,--build-id=none main.c -o start-main.nopie'
gcc -O0 -Wall -Wextra -fno-pie -no-pie -Wl,--build-id=none "$ROOT/main.c" -o start-main.nopie
echo '$ cp start-main.pie start-main.pie.stripped && strip --strip-all start-main.pie.stripped'
cp start-main.pie start-main.pie.stripped
strip --strip-all start-main.pie.stripped
echo '$ gcc -O0 -Wall -Wextra -fno-pie -no-pie -nostdlib -static -Wl,--build-id=none -Wl,-e,custom_entry custom-entry.c -o custom-entry'
gcc -O0 -Wall -Wextra -fno-pie -no-pie -nostdlib -static \
    -Wl,--build-id=none -Wl,-e,custom_entry "$ROOT/custom-entry.c" -o custom-entry

for f in start-main.pie start-main.nopie start-main.pie.stripped custom-entry; do
    stat -c "$f size=%s bytes" "$f"
    sha256sum "$f"
done

echo
echo '===== execute the samples built above ====='
echo '$ ./start-main.pie  (run 1)'
PIE_RUN1=$(./start-main.pie)
echo "$PIE_RUN1"
echo '$ ./start-main.pie  (run 2)'
PIE_RUN2=$(./start-main.pie)
echo "$PIE_RUN2"
echo '$ ./start-main.nopie'
NOPIE_RUN=$(./start-main.nopie)
echo "$NOPIE_RUN"
echo '$ ./custom-entry; echo custom_entry_exit=$?'
set +e
./custom-entry
CUSTOM_RC=$?
set -e
echo "custom_entry_exit=$CUSTOM_RC"
[ "$CUSTOM_RC" -eq 0 ]

symbol_value() {
    local f=$1 name=$2
    nm -n "$f" | awk -v want="$name" '$3 == want { print $1; found=1 } END { if (!found) exit 1 }'
}

MAIN_PIE=$(symbol_value start-main.pie main)
MAIN_NOPIE=$(symbol_value start-main.nopie main)
ENTRY_PIE=$(readelf -hW start-main.pie | awk '/Entry point address:/ {print $4}')
ENTRY_NOPIE=$(readelf -hW start-main.nopie | awk '/Entry point address:/ {print $4}')
START_PIE=$(symbol_value start-main.pie _start)
START_NOPIE=$(symbol_value start-main.nopie _start)

runtime_address() {
    printf '%s\n' "$1" | sed -n 's/^main_runtime=//p'
}

print_bias() {
    local label=$1 runtime=$2 linked=$3 entry=$4
    local runtime_num linked_num bias entry_num
    runtime_num=$((runtime))
    linked_num=$((16#${linked#0x}))
    entry_num=$((16#${entry#0x}))
    bias=$((runtime_num - linked_num))
    printf '%s main_linked=0x%s main_runtime=%s load_bias=0x%x derived_entry_runtime=0x%x\n' \
        "$label" "$linked" "$runtime" "$bias" "$((bias + entry_num))"
    if [ $((bias & 4095)) -ne 0 ]; then
        echo "ERROR: $label load bias is not page aligned"
        exit 1
    fi
}

echo
echo '===== derive PIE load bias from runtime main minus st_value ====='
print_bias pie_run1 "$(runtime_address "$PIE_RUN1")" "$MAIN_PIE" "$ENTRY_PIE"
print_bias pie_run2 "$(runtime_address "$PIE_RUN2")" "$MAIN_PIE" "$ENTRY_PIE"
print_bias nopie "$(runtime_address "$NOPIE_RUN")" "$MAIN_NOPIE" "$ENTRY_NOPIE"

inspect_header() {
    local f=$1
    echo
    echo "===== readelf -hW $f ====="
    echo "\$ readelf -hW $f"
    readelf -hW "$f"
}

inspect_header start-main.pie
inspect_header start-main.nopie
inspect_header start-main.pie.stripped
inspect_header custom-entry

inspect_symbols() {
    local f=$1
    echo
    echo "===== selected readelf -sW $f ====="
    echo "\$ readelf -sW $f (selected symbol rows and table names)"
    readelf -sW "$f" | awk '/Symbol table/ || $8 ~ /^(_start|main|__libc_start_main|printf)(@|@@|$)/'
    echo "\$ nm -n $f (selected symbols)"
    if ! nm -n "$f" | awk '$3 ~ /^(_start|main|__libc_start_main)$/'; then
        echo "nm_exit=$? (usually no symbols for the stripped sample)"
    fi
}

inspect_symbols start-main.pie
inspect_symbols start-main.nopie
inspect_symbols start-main.pie.stripped
inspect_symbols custom-entry

inspect_segments() {
    local f=$1
    echo
    echo "===== readelf -lW $f (INTERP and LOAD rows) ====="
    readelf -lW "$f" | awk '/INTERP|LOAD|Requesting program interpreter/'
}

inspect_segments start-main.pie
inspect_segments start-main.nopie
echo
echo '===== readelf -lW custom-entry (INTERP and LOAD rows) ====='
readelf -lW custom-entry | awk '/INTERP|LOAD|Requesting program interpreter/ || /There is no program interpreter/'

disassemble() {
    local f=$1 symbol=$2
    echo
    echo "===== objdump -d -M intel --disassemble=$symbol $f ====="
    objdump -d -M intel --disassemble="$symbol" "$f"
}

disassemble start-main.pie _start
disassemble start-main.pie main
disassemble start-main.nopie _start
disassemble start-main.nopie main
disassemble custom-entry custom_entry

for f in start-main.pie start-main.nopie; do
    echo
    echo "===== objdump PLT sections $f ====="
    for sec in .plt .plt.sec; do
        if readelf -SW "$f" | grep -q " $sec "; then
            echo "\$ objdump -d -M intel -j $sec $f"
            objdump -d -M intel -j "$sec" "$f"
        fi
    done
    echo
    echo "===== readelf -rW $f ====="
    readelf -rW "$f"
done

echo
echo '===== readelf -dW start-main.pie (NEEDED/DEBUG/FLAGS) ====='
readelf -dW start-main.pie | awk '/NEEDED|DEBUG|FLAGS/'

echo
echo '===== assertions ====='
address_equal() {
    local left=$1 right=$2
    [ "$((16#${left#0x}))" -eq "$((16#${right#0x}))" ]
}
if address_equal "$ENTRY_PIE" "$START_PIE"; then
    echo "PASS pie e_entry == _start ($ENTRY_PIE)"
else
    echo "ERROR: pie e_entry != _start"
    exit 1
fi
if address_equal "$ENTRY_NOPIE" "$START_NOPIE"; then
    echo "PASS nopie e_entry == _start ($ENTRY_NOPIE)"
else
    echo "ERROR: nopie e_entry != _start"
    exit 1
fi
if ! address_equal "$MAIN_PIE" "$START_PIE"; then
    echo 'PASS pie main differs from _start'
else
    echo 'ERROR: pie main equals _start'
    exit 1
fi
if ! address_equal "$MAIN_NOPIE" "$START_NOPIE"; then
    echo 'PASS nopie main differs from _start'
else
    echo 'ERROR: nopie main equals _start'
    exit 1
fi
if readelf -sW start-main.pie | awk '$8 ~ /^__libc_start_main(@|@@|$)/ && $7 == "UND" {found=1} END {exit !found}'; then
    echo 'PASS __libc_start_main is UND in the dynamic symbol table'
else
    echo 'ERROR: expected undefined __libc_start_main was not found'
    exit 1
fi
if ! readelf -sW start-main.pie.stripped | awk '$8 ~ /^(_start|main)$/ {found=1} END {exit found ? 0 : 1}'; then
    echo 'PASS stripped copy has no _start or main in remaining symbol tables'
else
    echo 'ERROR: stripped copy still exposes _start or main'
    exit 1
fi
CUSTOM_ENTRY=$(symbol_value custom-entry custom_entry)
CUSTOM_E_ENTRY=$(readelf -hW custom-entry | awk '/Entry point address:/ {print $4}')
if address_equal "$CUSTOM_E_ENTRY" "$CUSTOM_ENTRY"; then
    echo "PASS custom-entry e_entry == custom_entry ($CUSTOM_ENTRY), with no _start or main"
else
    echo 'ERROR: custom-entry e_entry != custom_entry'
    exit 1
fi
if nm -n custom-entry | awk '$3 == "main" || $3 == "_start" {found=1} END {exit found ? 0 : 1}'; then
    echo 'ERROR: custom-entry unexpectedly contains main or _start'
    exit 1
else
    echo 'PASS custom-entry has neither main nor _start'
fi

echo
echo '===== address summary ====='
printf 'sample\te_type\te_entry\t_start\tmain\t__libc_start_main\n'
printf 'pie\tDYN\t%s\t%s\t%s\tUND\n' "$ENTRY_PIE" "$START_PIE" "$MAIN_PIE"
printf 'nopie\tEXEC\t%s\t%s\t%s\tUND\n' "$ENTRY_NOPIE" "$START_NOPIE" "$MAIN_NOPIE"
printf 'pie.stripped\tDYN\t%s\tABSENT\tABSENT\tUND\n' "$ENTRY_PIE"
printf 'custom-entry\tEXEC\t%s\tABSENT\tABSENT\tNOT_LINKED\n' "$CUSTOM_ENTRY"

echo
echo '===== all requested inspections finished ====='
