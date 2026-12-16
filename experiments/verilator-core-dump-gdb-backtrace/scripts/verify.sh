#!/usr/bin/env bash
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT" || exit 1
mkdir -p results run/debug run/release

pass_count=0
fail_count=0

pass() {
    pass_count=$((pass_count + 1))
    printf 'PASS %s\n' "$1"
}

fail() {
    fail_count=$((fail_count + 1))
    printf 'FAIL %s\n' "$1"
}

assert_eq() {
    local actual=$1 expected=$2 label=$3
    if [[ "$actual" == "$expected" ]]; then
        pass "$label: $actual"
    else
        fail "$label: expected [$expected], got [$actual]"
    fi
}

assert_ne() {
    local actual=$1 unexpected=$2 label=$3
    if [[ "$actual" != "$unexpected" ]]; then
        pass "$label: $actual"
    else
        fail "$label: both values are $actual"
    fi
}

assert_contains() {
    local file=$1 pattern=$2 label=$3
    if grep -Eq "$pattern" "$file"; then
        pass "$label"
    else
        fail "$label (missing pattern: $pattern)"
    fi
}

assert_not_contains() {
    local file=$1 pattern=$2 label=$3
    if grep -Eq "$pattern" "$file"; then
        fail "$label (unexpected pattern: $pattern)"
    else
        pass "$label"
    fi
}

printf '$ bash scripts/verify.sh\n'
printf '\n=== ENVIRONMENT ===\n'
{
    grep '^PRETTY_NAME=' /etc/os-release
    printf 'architecture='; uname -m
    verilator --version
    g++ --version | head -1
    gdb --version | head -1
    readelf --version | head -1
    printf 'core_pattern='; cat /proc/sys/kernel/core_pattern
    printf 'initial_core_ulimit='; ulimit -c
} | tee results/environment.txt

printf '\n=== NORMAL CONTROL ===\n'
(
    cd run/debug || exit 1
    ../../build/debug/Vtop +normal
) > run/debug/normal.stdout 2>&1
normal_rc=$?
cat run/debug/normal.stdout
assert_eq "$normal_rc" "0" "normal exit status"
assert_contains run/debug/normal.stdout 'DPI_NORMAL cycle=7 marker=112' "normal DPI branch executed"
assert_contains run/debug/normal.stdout 'SV_AFTER_DPI' "SystemVerilog resumed after DPI"
assert_contains run/debug/normal.stdout 'TB_NORMAL_DONE' "C++ testbench reached normal return"

printf '\n=== EXPECTED CRASH AND KERNEL CORE ===\n'
if ! find run/debug -maxdepth 1 -type f -name 'core*' -delete; then
    printf 'ERROR could not remove old core files; refusing to risk reusing one\n'
    exit 1
fi
: > run/debug/crash-start.marker
(
    cd run/debug || exit 1
    ulimit -c unlimited
    ../../build/debug/Vtop +crash
) > run/debug/crash.stdout 2>&1
crash_rc=$?
cat run/debug/crash.stdout
assert_eq "$crash_rc" "139" "crash shell status is 128+SIGSEGV(11)"
assert_contains run/debug/crash.stdout 'DPI_ENTER cycle=7 token=105 marker=112 crash=1' "crash path reached expected DPI call"

core=$(find run/debug -maxdepth 1 -type f \( -name core -o -name 'core.[0-9]*' \) -print | head -1)
if [[ -z "$core" || ! -s "$core" || ! "$core" -nt run/debug/crash-start.marker ]]; then
    printf 'ERROR no fresh non-empty kernel core found; inspect ulimit, core_pattern, dumpable and writable cwd\n'
    fail "fresh kernel core exists"
    printf '\nSUMMARY assertions_pass=%d assertions_fail=%d\n' "$pass_count" "$fail_count"
    exit 1
fi
pass "fresh kernel core exists: $core"
core_bytes=$(wc -c < "$core" | tr -d ' ')
printf 'core_bytes=%s\n' "$core_bytes"
readelf -h "$core" > results/core-elf-header.txt 2>&1
assert_contains results/core-elf-header.txt 'Type:[[:space:]]+CORE' "core is an ELF CORE file"

printf '\n=== BUILD IDS AND SIZES ===\n'
readelf -n build/debug/Vtop > results/build-id-debug.txt
readelf -n build/stripped/Vtop > results/build-id-stripped.txt
readelf -n build/release/Vtop > results/build-id-release.txt
cat results/build-id-debug.txt results/build-id-stripped.txt results/build-id-release.txt | grep 'Build ID'
debug_id=$(sed -n 's/.*Build ID: //p' results/build-id-debug.txt | head -1)
stripped_id=$(sed -n 's/.*Build ID: //p' results/build-id-stripped.txt | head -1)
release_id=$(sed -n 's/.*Build ID: //p' results/build-id-release.txt | head -1)
assert_eq "$stripped_id" "$debug_id" "stripped copy retains the same Build ID"
assert_ne "$release_id" "$debug_id" "release rebuild has a different Build ID"
printf 'debug_bytes=%s stripped_bytes=%s release_bytes=%s\n' \
    "$(wc -c < build/debug/Vtop | tr -d ' ')" \
    "$(wc -c < build/stripped/Vtop | tr -d ' ')" \
    "$(wc -c < build/release/Vtop | tr -d ' ')"

printf '\n=== GDB DEBUG BUILD WITH CORE ===\n'
gdb -q -nx -batch -x gdb/debug.gdb build/debug/Vtop "$core" > results/gdb-debug.txt 2>&1
debug_gdb_rc=$?
sed -n '1,73p' results/gdb-debug.txt
assert_eq "$debug_gdb_rc" "0" "debug GDB batch exit status"
assert_contains results/gdb-debug.txt 'Program terminated with signal SIGSEGV, Segmentation fault' "core records SIGSEGV"
assert_contains results/gdb-debug.txt '#0[[:space:]]+inspect_packet \(cycle=7, token=105\) at .*dpi_tb\.cpp:22' "frame 0 is DPI function at null-store line"
assert_contains results/gdb-debug.txt '\*packet = static_cast<int>\(local_marker\);' "source list shows the failing store"
assert_contains results/gdb-debug.txt '#1.*Vtop___024root____Vdpiimwrap_top__DOT__inspect_packet_TOP.*DepSet_h84412442__0\.cpp:18' "frame 1 is generated DPI wrapper at its C++ call line"
assert_contains results/gdb-debug.txt 'inspect_packet\(cycle__Vcvt, token__Vcvt\);' "frame 1 source list shows call into DPI"
assert_contains results/gdb-debug.txt '#2.*Vtop___024root___eval_initial__TOP.*Slow\.cpp:32' "frame 2 is generated initial-block evaluation"
assert_contains results/gdb-debug.txt '#6.*main \(argc=2, argv=.*\) at .*verilator_main\.cpp:12' "frame 6 is C++ testbench main"
assert_contains results/gdb-debug.txt '^cycle = 7$' "frame 0 argument cycle is readable"
assert_contains results/gdb-debug.txt '^token = 105$' "frame 0 argument token is readable"
assert_contains results/gdb-debug.txt '^local_marker = 112$' "frame 0 local marker is readable"
assert_contains results/gdb-debug.txt '^packet = 0x0$' "null packet is readable"
assert_contains results/gdb-debug.txt 'Shared Object Library' "shared-library table is present"
assert_contains results/gdb-debug.txt 'libc\.so\.6' "libc mapping is identified"
assert_contains results/gdb-debug.txt 'Symbols from ".*build/debug/Vtop"' "GDB loaded the intended debug executable"
assert_contains results/gdb-debug.txt "Local core dump file:" "GDB attached the intended core"

readelf --debug-dump=decodedline build/debug/Vtop > results/debug-line-table.txt 2>&1
readelf_rc=$?
assert_eq "$readelf_rc" "0" "DWARF decodedline readelf exit status"
sv_line_hits=$(grep -cE '(^|/)rtl/top\.sv' results/debug-line-table.txt || true)
assert_eq "$sv_line_hits" "0" "DWARF line-table entries referring to rtl/top.sv"

printf '\n=== GDB STRIPPED COPY WITH THE SAME CORE ===\n'
gdb -q -nx -batch -x gdb/stripped.gdb build/stripped/Vtop "$core" > results/gdb-stripped.txt 2>&1
stripped_gdb_rc=$?
sed -n '13,45p' results/gdb-stripped.txt
assert_eq "$stripped_gdb_rc" "0" "stripped GDB batch exit status"
assert_contains results/gdb-stripped.txt 'Program terminated with signal SIGSEGV, Segmentation fault' "stripped analysis still reads signal from core"
assert_contains results/gdb-stripped.txt '#0[[:space:]]+0x[0-9a-f]+ in \?\? \(\)' "stripped frame 0 has address but no function name"
assert_not_contains results/gdb-stripped.txt 'dpi_tb\.cpp:22' "stripped output has no DPI source line"
assert_contains results/gdb-stripped.txt 'No symbol table info available' "stripped frame locals and source are unavailable"

printf '\n=== DELIBERATE RELEASE/CORE MISMATCH ===\n'
gdb -q -nx -batch -x gdb/mismatch.gdb build/release/Vtop "$core" > results/gdb-mismatch.txt 2>&1
mismatch_gdb_rc=$?
sed -n '13,30p' results/gdb-mismatch.txt
assert_eq "$mismatch_gdb_rc" "0" "mismatched GDB still starts; this is not a validity guarantee"
assert_contains results/gdb-mismatch.txt 'Program terminated with signal SIGSEGV, Segmentation fault' "mismatched analysis still reads the termination signal"
assert_contains results/gdb-mismatch.txt '#1[[:space:]]+0x[0-9a-f]+ in \?\? \(\)' "mismatched output contains an address-only frame 1"
assert_contains results/gdb-mismatch.txt '#2[[:space:]]+0x[0-9a-f]+ in \?\? \(\)' "mismatched output contains an address-only frame 2"
assert_not_contains results/gdb-mismatch.txt 'Vtop___024root____Vdpiimwrap' "mismatched stack loses the generated DPI caller"
assert_not_contains results/gdb-mismatch.txt 'dpi_tb\.cpp:22' "mismatched stack loses the DPI source location"
if grep -q 'warning: core file may not match specified executable file' results/gdb-mismatch.txt; then
    printf 'OBSERVATION mismatch warning=present\n'
else
    printf 'OBSERVATION mismatch warning=absent; Build ID comparison caught what the launch did not announce\n'
fi

printf '\nSUMMARY assertions_pass=%d assertions_fail=%d core_origin=kernel\n' \
    "$pass_count" "$fail_count"
if [[ "$fail_count" -ne 0 ]]; then
    exit 1
fi
exit 0
