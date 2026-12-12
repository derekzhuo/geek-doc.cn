#!/usr/bin/env bash
# Deterministic verification. Wall-clock numbers are never asserted; this
# script checks rebuild sets, PCH hit markers, ccache counters and functional
# signatures. Exits non-zero on the first failed assertion.
set -euo pipefail
cd "$(dirname "$0")"
MARKER=tools/.marker-verify
PASS=0
FAIL=0

ok()   { echo "ASSERT PASS: $1"; PASS=$((PASS + 1)); }
bad()  { echo "ASSERT FAIL: $1"; FAIL=$((FAIL + 1)); }
check(){ if [ "$1" = "$2" ]; then ok "$3 (= $1)"; else bad "$3 (got '$1' want '$2')"; fi; }

snapshot_rebuilt() {
  find build -name '*.o' -newer "$MARKER" -type f | sed 's#^build/##' | sort
}

total_objs() { find build -name '*.o' -type f | wc -l | tr -d ' '; }

baseline() {
  local pch=$1
  make distclean >/dev/null
  make PCH="$pch" verilate >/dev/null
  make PCH="$pch" -j"$(nproc)" >/dev/null
}

echo "==================== verify: toolchain ===================="
g++ --version | head -1 | tee results/verify.log
verilator --version | tee -a results/verify.log
ccache --version | head -1 | tee -a results/verify.log

echo "==================== verify: PCH mechanics ===================="
make -p 2>/dev/null > /tmp/v-mkdb-1.log
BASEFLAGS=$(sed -n 's/^BASEFLAGS := //p' /tmp/v-mkdb-1.log | sed -n '1p')
rm -f /tmp/v-mkdb-1.log
baseline on
if [ -f dpi/sim_pch.hh.gch ]; then ok "PCH=on produces dpi/sim_pch.hh.gch"; else bad "missing .gch with PCH=on"; fi
# -H trace on a real TU, PCH on
# shellcheck disable=SC2086
g++ $BASEFLAGS -include sim_pch.hh -H -c dpi/dpi_bank0.cpp -o /tmp/v-on.o 2> /tmp/H-on.log || true
if grep -q '^! .*sim_pch\.hh\.gch' /tmp/H-on.log; then
  ok "PCH=on -H shows the '!' precompiled header hit marker"
else
  bad "PCH=on -H missing the .gch hit marker"
fi

baseline off
if [ ! -f dpi/sim_pch.hh.gch ]; then ok "PCH=off leaves no .gch on disk"; else bad "stray .gch with PCH=off"; fi
# shellcheck disable=SC2086
g++ $BASEFLAGS -H -c dpi/dpi_bank0.cpp -o /tmp/v-off.o 2> /tmp/H-off.log || true
if grep -q '\.gch' /tmp/H-off.log; then bad "PCH=off -H unexpectedly references a .gch"; else ok "PCH=off -H contains no .gch reference"; fi
cp /tmp/H-on.log results/verify-H-on.log
cp /tmp/H-off.log results/verify-H-off.log
rm -f /tmp/v-on.o /tmp/v-off.o /tmp/H-on.log /tmp/H-off.log

echo "==================== verify: rebuild sets, both PCH configs ===================="
for pch in off on; do
  # Scenario 1: clean build rebuilds every object.
  make distclean >/dev/null
  rm -f "$MARKER"; touch "$MARKER"
  make PCH="$pch" verilate >/dev/null
  make PCH="$pch" -j"$(nproc)" >/dev/null
  rebuilt=$(snapshot_rebuilt | wc -l | tr -d ' ')
  total=$(total_objs)
  check "$rebuilt" "$total" "PCH=$pch clean build rebuilds all $total objects"

  # Scenario 2: touch one RTL file, verilator regenerates.
  baseline "$pch"
  rm -f "$MARKER"; touch "$MARKER"
  touch rtl/top.sv
  make PCH="$pch" -j"$(nproc)" --debug=b > /tmp/dbg-rtl.log 2>&1
  rebuilt=$(snapshot_rebuilt)
  echo "$rebuilt" > "/tmp/rebuilt-rtl-$pch.txt"
  bad_dpi=$(echo "$rebuilt" | grep -c '^dpi/' || true)
  bad_rt=$(echo "$rebuilt" | grep -c '^rt/' || true)
  check "$bad_dpi" "0" "PCH=$pch RTL touch leaves every DPI object untouched"
  check "$bad_rt" "0" "PCH=$pch RTL touch leaves every runtime object untouched"
  gen_n=$(echo "$rebuilt" | grep -c '^gen/' || true)
  gen_total=$(find build/gen -name '*.o' | wc -l | tr -d ' ')
  check "$gen_n" "$gen_total" "PCH=$pch RTL touch rebuilds all $gen_total generated objects"
  if echo "$rebuilt" | grep -q '^cpp/tb_main\.o$'; then ok "PCH=$pch RTL touch rebuilds tb_main.o (includes Vtop.h)"; else bad "PCH=$pch tb_main.o not rebuilt after RTL touch"; fi
  if echo "$rebuilt" | grep -q '^cpp/checker\.o$'; then bad "PCH=$pch checker.o should not rebuild (no Vtop.h include)"; else ok "PCH=$pch checker.o untouched after RTL touch"; fi
  if grep -q "verilator .*--cc" /tmp/dbg-rtl.log; then ok "PCH=$pch make debug log shows verilator re-invoked"; else bad "PCH=$pch verilator not re-invoked after RTL touch"; fi
  cp /tmp/dbg-rtl.log "results/verify-debug-rtl-$pch.log"

  # Scenario 3: edit one DPI source file.
  baseline "$pch"
  rm -f "$MARKER"; touch "$MARKER"
  echo '// PCH-VERIFY-MARKER' >> dpi/dpi_bank3.cpp
  make PCH="$pch" -j"$(nproc)" >/dev/null
  rebuilt=$(snapshot_rebuilt)
  sed -i '/PCH-VERIFY-MARKER/d' dpi/dpi_bank3.cpp
  n=$(echo "$rebuilt" | grep -c . || true)
  check "$n" "1" "PCH=$pch DPI edit rebuilds exactly one object"
  if echo "$rebuilt" | grep -q '^dpi/dpi_bank3\.o$'; then ok "PCH=$pch the single rebuilt object is dpi/dpi_bank3.o"; else bad "PCH=$pch unexpected rebuild set: $(echo "$rebuilt" | tr '\n' ' ')"; fi
  rm -f "$MARKER"
done

echo "==================== verify: functional signature invariant ===================="
checksums=$(
  for pch in off on; do
    baseline "$pch"; ./build/vtop_sim
    make distclean >/dev/null; rm -f tools/.marker-verify; touch tools/.marker-verify
    make PCH="$pch" verilate >/dev/null; make PCH="$pch" -j"$(nproc)" >/dev/null
    touch rtl/top.sv; make PCH="$pch" -j"$(nproc)" >/dev/null; ./build/vtop_sim
    baseline "$pch"
    echo '// PCH-VERIFY-MARKER' >> dpi/dpi_bank3.cpp
    make PCH="$pch" -j"$(nproc)" >/dev/null
    sed -i '/PCH-VERIFY-MARKER/d' dpi/dpi_bank3.cpp
    ./build/vtop_sim
  done | sed 's/.*checksum=\(0x[0-9a-f]*\).*/\1/'
)
uniq_sum=$(echo "$checksums" | sort -u)
n_uniq=$(echo "$uniq_sum" | grep -c .)
check "$n_uniq" "1" "all six builds converge on one checksum ($uniq_sum)"
if ./build/vtop_sim | grep -q 'cycles=2000'; then ok "simulator reports cycles=2000"; else bad "unexpected smoke output: $(./build/vtop_sim)"; fi

echo "==================== verify: ccache interaction ===================="
run_cc_warm() {
  local name=$1 pch=$2
  local dir="$PWD/.ccache-verify-$name"
  rm -rf "$dir"
  make PCH="$pch" USE_CCACHE=1 distclean >/dev/null
  export CCACHE_DIR="$dir"
  ccache -z >/dev/null
  make PCH="$pch" USE_CCACHE=1 verilate >/dev/null
  make PCH="$pch" USE_CCACHE=1 -j"$(nproc)" >/dev/null      # cold: populate
  make PCH="$pch" USE_CCACHE=1 clean-obj >/dev/null
  ccache -z >/dev/null
  make PCH="$pch" USE_CCACHE=1 -j"$(nproc)" >/dev/null      # warm: expect hits
  ccache -s | tee "results/verify-ccache-$name.log"
  unset CCACHE_DIR
  rm -rf "$dir"
}
warm_pchoff=$(run_cc_warm pchoff off)
warm_pchon=$(run_cc_warm pchon on)

miss_off=$(echo "$warm_pchoff" | awk '/^[[:space:]]*Misses:/ {print $2; exit}')
miss_on=$(echo "$warm_pchon" | awk '/^[[:space:]]*Misses:/ {print $2; exit}')
check "${miss_off:-x}" "0" "ccache warm rebuild with PCH=off: zero misses"
check "${miss_on:-x}" "0" "ccache warm rebuild with PCH=on: zero misses"
hits_off=$(echo "$warm_pchoff" | awk '/^[[:space:]]*Hits:/ {print $2; exit}')
hits_on=$(echo "$warm_pchon" | awk '/^[[:space:]]*Hits:/ {print $2; exit}')
if [ "${hits_off:-0}" -gt 0 ] 2>/dev/null; then ok "ccache PCH=off warm hits=$hits_off"; else bad "ccache PCH=off recorded no hits"; fi
if [ "${hits_on:-0}" -gt 0 ] 2>/dev/null; then ok "ccache PCH=on warm hits=$hits_on (PCH compilations are cacheable)"; else bad "ccache PCH=on recorded no hits"; fi

# Probe: on a cold ccache call the real compiler runs and consumes the .gch;
# the identical second call (same arguments, no -H) is a direct hit that never
# starts g++, so its stderr is empty.
make distclean >/dev/null
make PCH=on verilate >/dev/null
make PCH=on dpi/sim_pch.hh.gch >/dev/null
make PCH=on -p 2>/dev/null > /tmp/v-mkdb-2.log
BASEFLAGS=$(sed -n 's/^BASEFLAGS := //p' /tmp/v-mkdb-2.log | sed -n '1p')
rm -f /tmp/v-mkdb-2.log
probe_dir="$PWD/.ccache-verify-probe"
export CCACHE_DIR="$probe_dir"
rm -rf "$probe_dir"; ccache -z >/dev/null
# Two identical calls without -H: first one misses, second one is a direct
# hit that never starts g++ and therefore emits nothing on stderr.
ccache g++ $BASEFLAGS -include sim_pch.hh -c dpi/dpi_bank0.cpp -o /tmp/probe-a.o 2> /tmp/probe-a.err || true
: > /tmp/probe-b.err
ccache g++ $BASEFLAGS -include sim_pch.hh -c dpi/dpi_bank0.cpp -o /tmp/probe-b.o 2> /tmp/probe-b.err || true
ccache -s | tee results/verify-ccache-probe.log >/dev/null
if [ ! -s /tmp/probe-b.err ]; then ok "warm ccache call is a silent direct hit (g++ never started)"; else bad "warm ccache call emitted compiler output: $(cat /tmp/probe-b.err)"; fi
direct_hits=$(awk '/^[[:space:]]+Direct:/ {print $2; exit}' results/verify-ccache-probe.log)
if [ "${direct_hits:-0}" -ge 1 ] 2>/dev/null; then ok "ccache manifest records a Direct hit for the PCH compilation ($direct_hits)"; else bad "no Direct hit recorded for PCH compilation"; fi
unset CCACHE_DIR
# Separate fresh cache: a cold call with -H must show the .gch marker,
# proving the miss path runs the real compiler and consumes the PCH.
probe_h_dir="$PWD/.ccache-verify-probe-h"
export CCACHE_DIR="$probe_h_dir"
rm -rf "$probe_h_dir"; ccache -z >/dev/null
ccache g++ $BASEFLAGS -include sim_pch.hh -H -c dpi/dpi_bank0.cpp -o /tmp/probe-c.o 2> /tmp/probe-c.log || true
if grep -q 'sim_pch\.hh\.gch' /tmp/probe-c.log; then ok "cold ccache call still reaches g++ and consumes the .gch"; else bad "cold ccache call shows no .gch trace"; fi
unset CCACHE_DIR
rm -rf "$probe_dir" "$probe_h_dir" /tmp/probe-a.o /tmp/probe-b.o /tmp/probe-c.o /tmp/probe-a.err /tmp/probe-b.err /tmp/probe-c.log

make distclean >/dev/null
echo
echo "VERIFY SUMMARY: pass=$PASS fail=$FAIL"
if [ "$FAIL" -ne 0 ]; then echo "VERIFY FAILED"; exit 1; fi
echo "VERIFY ALL-OK ($PASS assertions)"
