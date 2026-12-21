#!/usr/bin/env bash
set -euo pipefail

cd /exp
echo "================ X86_64 / UBUNTU 24.04 ================"
echo "-- date (UTC) / host machine --"
date -u '+%Y-%m-%dT%H:%M:%SZ'
uname -m
echo "-- tool versions --"
gcc --version | awk 'NR == 1'
readelf --version | awk 'NR == 1'
ld --version | awk 'NR == 1'
ldd --version | awk 'NR == 1'
python3 --version
if command -v clang >/dev/null 2>&1; then
  clang --version | awk 'NR == 1'
else
  echo "clang: MISSING (not installed; no compiler substitution)"
fi
if command -v dpkg-query >/dev/null 2>&1; then
  dpkg-query -W -f='coreutils ${Version}\n' coreutils
fi

BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT
cd "$BUILD"

cat > hello.c <<'EOF'
int main(void) { return 0; }
EOF

echo
echo "-- build commands --"
echo "gcc -O2 -o hello-dynamic hello.c"
gcc -O2 -o hello-dynamic hello.c
echo "gcc -O2 -no-pie -o hello-nopie hello.c"
gcc -O2 -no-pie -o hello-nopie hello.c
if gcc -O2 -static -o hello-static hello.c 2>static-build.err; then
  echo "gcc -O2 -static -o hello-static hello.c: OK"
else
  echo "gcc -static: BUILD_FAILED"
  cat static-build.err
fi
if gcc -O2 -static-pie -o hello-static-pie hello.c 2>static-pie-build.err; then
  echo "gcc -O2 -static-pie -o hello-static-pie hello.c: OK"
else
  echo "gcc -static-pie: BUILD_FAILED"
  cat static-pie-build.err
fi
echo "gcc -O2 -c -o hello.o hello.c"
gcc -O2 -c -o hello.o hello.c
if gcc -O2 -m32 -c -o hello32.o hello.c 2>m32-build.err; then
  echo "gcc -O2 -m32 -c -o hello32.o hello.c: OK (compile only; no 32-bit runtime)"
else
  echo "gcc -m32 -c: BUILD_FAILED"
  cat m32-build.err
fi
echo "gcc -O2 -shared -fPIC -o libhello.so hello.c"
gcc -O2 -shared -fPIC -o libhello.so hello.c

header_fields() {
  readelf -hW "$1" | grep -E 'Class:|Data:|Type:|Machine:|OS/ABI:|ABI Version:|Flags:'
}

inspect_sample() {
  local name="$1" path="$2" origin="$3"
  echo
  echo "===== SAMPLE $name ====="
  echo "source: $origin"
  sha256sum "$path"
  echo "-- readelf -hW selected fields --"
  header_fields "$path"
  echo "-- note sections --"
  readelf -SW "$path" | grep -E '\.note\.(ABI-tag|gnu\.build-id|gnu\.property)' || true
  echo "-- readelf -nW --"
  readelf -nW "$path" 2>&1 || true
  echo "-- direct byte/section parse --"
  python3 /exp/inspect_elf.py "$path"
}

for mode in dynamic nopie static static-pie; do
  if [[ -f "hello-$mode" ]]; then
    printf 'LINK-MODE %-11s ' "$mode"
    header_fields "hello-$mode" | awk -F: '/OS\/ABI|ABI Version|Flags:/ {gsub(/^[ \t]+/, "", $2); printf "%s=%s ", $1, $2} END {print ""}'
  fi
done

inspect_sample dynamic-pie hello-dynamic "gcc 13.3.0 default PIE, dynamically linked"
if [[ -f hello-static ]]; then
  inspect_sample static hello-static "gcc 13.3.0 -static; glibc static link"
fi
inspect_sample relocatable hello.o "gcc -O2 -c; not linked"
inspect_sample shared-object libhello.so "gcc -shared -fPIC; not an executable"
if [[ -f hello32.o ]]; then
  inspect_sample elf32-relocatable hello32.o "gcc -m32 -c; ELF32 header, no execution"
fi
inspect_sample coreutils-ls /bin/ls "Ubuntu coreutils free-software binary; static inspection only"
inspect_sample coreutils-true /bin/true "Ubuntu coreutils free-software binary; static inspection only"

echo
echo "===== ABI-TAG RAW BYTES: dynamic-pie ====="
readelf -x .note.ABI-tag hello-dynamic

echo
echo "===== SYMBOL VERSION REQUIREMENTS: dynamic-pie ====="
readelf -V hello-dynamic | grep -E 'Version needs section|File:|Name: GLIBC_' || true

echo
echo "===== STATIC-ONLY IDENT MUTATION ====="
python3 /exp/patch_ident.py hello-dynamic ident-osabi9-abiver7.elf --osabi 9 --abiversion 7
header_fields ident-osabi9-abiver7.elf
echo "-- ABI-tag remains unchanged after e_ident mutation --"
readelf -nW ident-osabi9-abiver7.elf | grep -E 'NT_GNU_ABI_TAG|OS: Linux' || true
echo "This mutated copy is for static parsing only and was never executed."

echo
echo "===== GLIBC STARTUP OBJECTS AND ABI-TAG ====="
for crt in /usr/lib/x86_64-linux-gnu/crt1.o /usr/lib/x86_64-linux-gnu/Scrt1.o; do
  echo "-- $crt --"
  header_fields "$crt"
  readelf -SW "$crt" | grep -E '\.note\.ABI-tag' || true
done
echo "-- one member of libc.a used by static linking --"
if ar p /usr/lib/x86_64-linux-gnu/libc.a memcpy.o > libc-memcpy.o 2>/dev/null; then
  echo "ar p libc.a memcpy.o"
  header_fields libc-memcpy.o
else
  echo "libc.a memcpy.o: NOT_FOUND"
fi

echo
echo "===== X86 BYTE-CHECK SUMMARY ====="
python3 /exp/inspect_elf.py \
  hello-dynamic hello-nopie hello.o libhello.so \
  $( [[ -f hello-static ]] && printf 'hello-static' ) \
  $( [[ -f hello-static-pie ]] && printf 'hello-static-pie' ) \
  $( [[ -f hello32.o ]] && printf 'hello32.o' ) \
  /bin/ls /bin/true ident-osabi9-abiver7.elf
