#!/usr/bin/env bash
# LC006 证据采集：同一 -O2 对象的 full / split / stripped / nog 四形态
# 体积、链接峰值 RSS、运行签名与崩溃栈符号化对照。
set -euo pipefail
cd "$(dirname "$0")"

CXX=${CXX:-g++}
OPT=(-O2 -Wall -Wextra)
CYCLES=2000000
SRC=(src/main.cpp src/model.cpp src/core.cpp)
R=results
mkdir -p "$R" build/obj-g build/obj-ng build/full build/split build/stripped build/nog

echo '== environment =='
{
  date -u +'date_utc=%Y-%m-%dT%H:%M:%SZ'
  uname -a
  echo "nproc=$(nproc)"
  "$CXX" --version | head -1
  gdb --version | head -1
  objcopy --version | head -1
  addr2line --version | head -1
} > "$R/env.log"

echo '== compile objects =='
for s in "${SRC[@]}"; do
  b=$(basename "$s" .cpp)
  "$CXX" "${OPT[@]}" -g   -c "$s" -o "build/obj-g/$b.o"
  "$CXX" "${OPT[@]}" -g0  -c "$s" -o "build/obj-ng/$b.o"
done

G_OBJS=(build/obj-g/main.o build/obj-g/model.o build/obj-g/core.o)
NG_OBJS=(build/obj-ng/main.o build/obj-ng/model.o build/obj-ng/core.o)

echo '== timed links (peak RSS via /usr/bin/time -v) =='
/usr/bin/time -v -o "$R/link-full.log"     "$CXX" "${OPT[@]}" -g  "${G_OBJS[@]}"  -o build/full/sim
cp build/full/sim build/split/sim
objcopy --only-keep-debug build/split/sim build/split/sim.debug
objcopy --strip-debug build/split/sim
objcopy --add-gnu-debuglink=build/split/sim.debug build/split/sim
cp build/full/sim build/stripped/sim
/usr/bin/time -v -o "$R/transform-stripped.log" strip --strip-all build/stripped/sim
/usr/bin/time -v -o "$R/link-nog.log"      "$CXX" "${OPT[@]}" -g0 "${NG_OBJS[@]}" -o build/nog/sim

echo '== artifact sizes =='
{
  echo '--- byte sizes ---'
  ls -l build/full/sim build/split/sim build/split/sim.debug build/stripped/sim build/nog/sim
  echo '--- size (text/data/bss) ---'
  size build/full/sim build/split/sim build/stripped/sim build/nog/sim
  echo '--- debug sections present? ---'
  for f in build/full/sim build/split/sim build/stripped/sim build/nog/sim; do
    printf '%s : ' "$f"
    readelf -S "$f" | grep -q '\.debug_info' && echo 'has .debug_info' || echo 'no .debug_info'
  done
  echo '--- split gnu_debuglink ---'
  readelf -x .gnu_debuglink build/split/sim || true
} > "$R/size.log"

echo '== functional run: signatures must match =='
{
  for f in full split stripped nog; do
    printf '%-9s ' "$f"
    /usr/bin/time -f 'elapsed=%e maxrss=%KB' -o "$R/run-$f.time" \
      "build/$f/sim" --cycles "$CYCLES" | tee "$R/run-$f.out"
    cat "$R/run-$f.time"
  done
} > "$R/runtime.log"

echo '== crash symbolization (null pointer deref) =='
GDB=(gdb -q -batch -ex 'set pagination off' -ex run -ex 'bt' -ex 'quit')
"${GDB[@]}" --args build/full/sim --crash    > "$R/gdb-full.log"     2>&1 || true
"${GDB[@]}" --args build/split/sim --crash   > "$R/gdb-split.log"    2>&1 || true
"${GDB[@]}" --args build/stripped/sim --crash > "$R/gdb-stripped.log" 2>&1 || true

echo '== addr2line cross-check on split debug =='
{
  echo 'addr2line against build/split/sim.debug for model.cpp frames:'
  nm -C build/split/sim.debug | grep -E 'TrafficModel::faulting_run|Datapath::push' | head
} > "$R/addr2line.log"

echo '== done; results in results/ =='
ls -1 "$R"
