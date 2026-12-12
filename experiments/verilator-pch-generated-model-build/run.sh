#!/usr/bin/env bash
# Full measurement pipeline for the Verilator PCH experiment.
# Runs inside the geek-eda:ccache container; every number lands in results/.
set -euo pipefail
cd "$(dirname "$0")"
RESULTS=results
mkdir -p "$RESULTS"
ROUNDS=${ROUNDS:-5}
CC_ROUNDS=${CC_ROUNDS:-3}

elapsed() { awk -v t0="$1" -v t1="$2" 'BEGIN { printf "%.3f", t1 - t0 }'; }

section() { echo; echo "==================== $1 ===================="; }

# grep under set -euo pipefail aborts the whole pipeline on zero matches;
# emit an explicit baseline note instead so empty evidence stays interpretable.
head_matches() {
  local pattern=$1 file=$2 n=$3 empty_note=$4
  local out
  out=$(grep -E "$pattern" "$file" | sed -n "1,${n}p" || true)
  if [ -n "$out" ]; then printf '%s\n' "$out"; else echo "$empty_note"; fi
}

# ---------------------------------------------------------------------------
# 1. Environment snapshot and g++ PCH smoke test
# ---------------------------------------------------------------------------
section "environment"
{
  date -u +"%Y-%m-%dT%H:%M:%SZ"
  uname -a
  g++ --version | head -1
  verilator --version
  ccache --version | head -1
  bash --version | head -1
  echo "nproc=$(nproc)"
  echo -n "absent tools (expect no paths): "
  for t in cmake ninja clang gdb valgrind zstd; do
    p=$(command -v "$t" || true)
    echo -n "$t=${p:-MISSING} "
  done
  echo
} | tee "$RESULTS/env.log"

section "g++ PCH smoke"
SMOKE=$(mktemp -d)
cat > "$SMOKE/heavy.hh" <<'EOF'
#include <vector>
#include <string>
#include <unordered_map>
#include <regex>
#include <random>
#include <sstream>
EOF
cat > "$SMOKE/use.cpp" <<'EOF'
#include "heavy.hh"
int run() { std::unordered_map<int, std::string> m; m[1] = "x"; return (int)m.size(); }
EOF
(
  cd "$SMOKE"
  g++ -O2 -std=c++17 -x c++-header heavy.hh -o heavy.hh.gch
  echo "--- gch produced ---"
  ls -l heavy.hh.gch
  echo "--- -H output, exclamation marks the precompiled header hit ---"
  g++ -O2 -std=c++17 -include heavy.hh -H -c use.cpp -o use.o 2>/tmp/smoke-h.log || true
  sed -n '1,5p' /tmp/smoke-h.log
  rm -f /tmp/smoke-h.log
) | tee "$RESULTS/pch-smoke.log"
rm -rf "$SMOKE"

# ---------------------------------------------------------------------------
# 2. Helpers for the main matrix
# ---------------------------------------------------------------------------
MARKER=tools/.marker-run

snapshot_rebuilt() {
  # Lists object files newer than the marker, one basename per line, sorted.
  find build -name '*.o' -newer "$MARKER" -type f | sed 's#^build/##' | sort
}

baseline_build() {
  local pch=$1
  make distclean >/dev/null
  make PCH="$pch" verilate >/dev/null
  make PCH="$pch" -j"$(nproc)" >/dev/null
}

run_scenario() {
  local pch=$1 scenario=$2 round=$3
  local log="$RESULTS/rebuild-scope-${pch}-${scenario}.log"
  local t0 t1 secs rebuilt count checksum
  rm -f "$MARKER"

  if [ "$scenario" = clean ]; then
    make distclean >/dev/null
    touch "$MARKER"
    t0=$(date +%s.%N)
    make PCH="$pch" verilate >/dev/null
    make PCH="$pch" -j"$(nproc)" >"$log" 2>&1
    t1=$(date +%s.%N)
  elif [ "$scenario" = rtl ]; then
    baseline_build "$pch"
    touch "$MARKER"
    touch rtl/top.sv
    t0=$(date +%s.%N)
    make PCH="$pch" -j"$(nproc)" --debug=b >"$log" 2>&1
    t1=$(date +%s.%N)
  elif [ "$scenario" = dpi ]; then
    baseline_build "$pch"
    touch "$MARKER"
    if grep -q PCH-EDIT-MARKER dpi/dpi_bank3.cpp; then
      sed -i '/PCH-EDIT-MARKER/d' dpi/dpi_bank3.cpp
    else
      echo '// PCH-EDIT-MARKER' >> dpi/dpi_bank3.cpp
    fi
    t0=$(date +%s.%N)
    make PCH="$pch" -j"$(nproc)" --debug=b >"$log" 2>&1
    t1=$(date +%s.%N)
  else
    echo "unknown scenario $scenario" >&2
    exit 2
  fi

  secs=$(elapsed "$t0" "$t1")
  rebuilt=$(snapshot_rebuilt)
  count=$(printf '%s\n' "$rebuilt" | grep -c . || true)
  checksum=$(./build/vtop_sim | sed 's/.*checksum=\(0x[0-9a-f]*\).*/\1/')
  printf 'PCH=%s SCEN=%s ROUND=%d SECONDS=%s REBUILT=%d CHECKSUM=%s\n' \
    "$pch" "$scenario" "$round" "$secs" "$count" "$checksum" | tee -a "$RESULTS/matrix.log"
  printf '%s\n' "$rebuilt" | sed "s/^/  rebuilt: /" | tee -a "$log" >/dev/null
}

# ---------------------------------------------------------------------------
# 3. Main matrix: 2 PCH configs x 3 scenarios x N rounds
# ---------------------------------------------------------------------------
section "main matrix"
rm -f "$RESULTS/matrix.log"
for pch in off on; do
  for scenario in clean rtl dpi; do
    for round in $(seq 1 "$ROUNDS"); do
      run_scenario "$pch" "$scenario" "$round"
    done
  done
done
# Restore dpi_bank3.cpp to its checked-in state.
sed -i '/PCH-EDIT-MARKER/d' dpi/dpi_bank3.cpp
rm -f "$MARKER"

# ---------------------------------------------------------------------------
# 4. -H evidence on a real project TU, both PCH configurations
# ---------------------------------------------------------------------------
section "header search evidence"
make -p 2>/dev/null > /tmp/mkdb-pch.log
BASEFLAGS=$(sed -n 's/^BASEFLAGS := //p' /tmp/mkdb-pch.log | sed -n '1p')
rm -f /tmp/mkdb-pch.log
for pch in off on; do
  make distclean >/dev/null
  make PCH="$pch" verilate >/dev/null
  if [ "$pch" = on ]; then
    make PCH=on dpi/sim_pch.hh.gch >/dev/null
    # shellcheck disable=SC2086
    g++ $BASEFLAGS -include sim_pch.hh -H -c dpi/dpi_bank0.cpp -o /tmp/probe-on.o 2> "$RESULTS/H-pch-on.log" || true
  else
    # shellcheck disable=SC2086
    g++ $BASEFLAGS -H -c dpi/dpi_bank0.cpp -o /tmp/probe-off.o 2> "$RESULTS/H-pch-off.log" || true
  fi
  echo "--- PCH=$pch first include lines ---" | tee "$RESULTS/H-pch-$pch.log.summary"
  head_matches 'sim_pch|gch' "$RESULTS/H-pch-$pch.log" 5 \
    "(baseline: no sim_pch/.gch reference in the -H trace; headers go through the normal include path)" \
    | tee -a "$RESULTS/H-pch-$pch.log.summary"
done
rm -f /tmp/probe-off.o /tmp/probe-on.o

# ---------------------------------------------------------------------------
# 5. PCH x ccache interaction: 4 configs, cold clean build vs warm rebuild
# ---------------------------------------------------------------------------
section "ccache interaction"
rm -f "$RESULTS/ccache-interaction.log"
cc_run() {
  local name=$1 use_cc=$2 pch=$3 phase=$4
  local round=${5:-${round:-na}}
  local dir="$PWD/.ccache-$name"
  export CCACHE_DIR="$dir"
  local t0 t1 secs
  if [ "$phase" = cold ]; then
    make PCH="$pch" USE_CCACHE="$use_cc" distclean >/dev/null
    rm -rf "$dir"
    [ "$use_cc" = 1 ] && ccache -z >/dev/null
    t0=$(date +%s.%N)
    make PCH="$pch" USE_CCACHE="$use_cc" verilate >/dev/null
    make PCH="$pch" USE_CCACHE="$use_cc" -j"$(nproc)" >/dev/null
    t1=$(date +%s.%N)
  else
    make PCH="$pch" USE_CCACHE="$use_cc" clean-obj >/dev/null
    [ "$use_cc" = 1 ] && ccache -z >/dev/null
    t0=$(date +%s.%N)
    make PCH="$pch" USE_CCACHE="$use_cc" -j"$(nproc)" >/dev/null
    t1=$(date +%s.%N)
  fi
  secs=$(elapsed "$t0" "$t1")
  local checksum
  checksum=$(./build/vtop_sim | sed 's/.*checksum=\(0x[0-9a-f]*\).*/\1/')
  {
    echo "=== cfg=$name ccache=$use_cc pch=$pch phase=$phase round=$round ==="
    echo "SECONDS=$secs CHECKSUM=$checksum"
    if [ "$use_cc" = 1 ]; then ccache -s; fi
  } | tee -a "$RESULTS/ccache-interaction.log"
  unset CCACHE_DIR
}

for round in $(seq 1 "$CC_ROUNDS"); do
  cc_run baseline   0 off cold
  cc_run baseline   0 off warm
  cc_run pchonly    0 on  cold
  cc_run pchonly    0 on  warm
  cc_run cconly     1 off cold
  cc_run cconly     1 off warm
  cc_run ccpch      1 on  cold
  cc_run ccpch      1 on  warm
done

# ---------------------------------------------------------------------------
# 6. Single-TU probe: who acts first when PCH and ccache are both enabled
# ---------------------------------------------------------------------------
section "single TU ccache+PCH probe"
PROBE=.ccache-probe
rm -rf "$PROBE"
make distclean >/dev/null
make PCH=on verilate >/dev/null
make PCH=on dpi/sim_pch.hh.gch >/dev/null
make PCH=on -p 2>/dev/null > /tmp/mkdb-probe.log
BASEFLAGS=$(sed -n 's/^BASEFLAGS := //p' /tmp/mkdb-probe.log | sed -n '1p')
rm -f /tmp/mkdb-probe.log
probe_a="$PWD/$PROBE-a"
probe_b="$PWD/$PROBE-b"
(
  echo "### cache A: identical production flags (no -H), miss then direct hit"
  export CCACHE_DIR="$probe_a"
  rm -rf "$probe_a"; ccache -z
  echo "--- call 1, cold: real g++ runs ---"
  ccache g++ $BASEFLAGS -include sim_pch.hh -c dpi/dpi_bank0.cpp -o /tmp/probe-a.o 2> /tmp/probe-a.err || true
  echo "stderr bytes: $(wc -c < /tmp/probe-a.err)"
  ccache -s | grep -E 'Cacheable|Direct|Preprocessed|Misses'
  echo "--- call 2, identical arguments: direct hit, expect zero stderr ---"
  ccache g++ $BASEFLAGS -include sim_pch.hh -c dpi/dpi_bank0.cpp -o /tmp/probe-b.o 2> /tmp/probe-b.err || true
  if [ -s /tmp/probe-b.err ]; then echo "unexpected compiler output:"; cat /tmp/probe-b.err; else echo "(silent: g++ never started, object served from cache)"; fi
  ccache -s | grep -E 'Cacheable|Direct|Preprocessed|Misses'

  echo
  echo "### cache B: diagnostic -H flag present on both calls"
  export CCACHE_DIR="$probe_b"
  rm -rf "$probe_b"; ccache -z
  echo "--- call 3, cold with -H: cache miss, real g++, .gch marker present ---"
  ccache g++ $BASEFLAGS -include sim_pch.hh -H -c dpi/dpi_bank0.cpp -o /tmp/probe-c.o 2>/tmp/probe-c.log || true
  head_matches 'gch|sim_pch' /tmp/probe-c.log 3 "(no -H output recorded for the cold call)"
  ccache -s | grep -E 'Cacheable|Direct|Preprocessed|Misses'
  echo "--- call 4, identical -H arguments: note which hit path is taken ---"
  ccache g++ $BASEFLAGS -include sim_pch.hh -H -c dpi/dpi_bank0.cpp -o /tmp/probe-d.o 2>/tmp/probe-d.log || true
  head_matches 'gch|sim_pch' /tmp/probe-d.log 3 "(no -H output: direct cache hit served the object without invoking g++)"
  ccache -s | grep -E 'Cacheable|Direct|Preprocessed|Misses'

  echo
  echo "--- effective PCH-related config ---"
  ccache -p | grep -iE 'pch|sloppiness|direct_mode'
) | tee "$RESULTS/ccache-pch-probe.log"
rm -f /tmp/probe-a.o /tmp/probe-b.o /tmp/probe-c.o /tmp/probe-d.o /tmp/probe-a.err /tmp/probe-b.err /tmp/probe-c.log /tmp/probe-d.log
rm -rf "$probe_a" "$probe_b"

# ---------------------------------------------------------------------------
# 7. Median summary
# ---------------------------------------------------------------------------
section "median summary"
awk '
function med(v, n,   a, i, r) {
  for (i = 1; i <= n; i++) a[i] = v[i]
  for (i = 1; i <= n; i++) for (r = i + 1; r <= n; r++) if (a[r] < a[i]) { t = a[i]; a[i] = a[r]; a[r] = t }
  if (n % 2) return a[int(n / 2) + 1]
  return (a[n / 2] + a[n / 2 + 1]) / 2
}
{
  pch = $1; sub("PCH=", "", pch)
  scen = $2; sub("SCEN=", "", scen)
  secs = $4; sub("SECONDS=", "", secs)
  key = pch "\t" scen
  vals[key, ++cnt[key]] = secs + 0
  order[key] = 1
}
END {
  printf "PCH\tSCEN\tROUNDS\tMEDIAN\tMIN\tMAX\n"
  for (k in order) {
    n = cnt[k]; mn = 1e9; mx = 0; delete tmp
    for (i = 1; i <= n; i++) { x = vals[k, i]; tmp[i] = x; if (x < mn) mn = x; if (x > mx) mx = x }
    printf "%s\t%d\t%.3f\t%.3f\t%.3f\n", k, n, med(tmp, n), mn, mx
  }
}' "$RESULTS/matrix.log" > /tmp/pch-summary-raw.tsv
{ sed -n '1p' /tmp/pch-summary-raw.tsv; tail -n +2 /tmp/pch-summary-raw.tsv | sort; } | tee "$RESULTS/summary.tsv"
rm -f /tmp/pch-summary-raw.tsv

section "done"
echo "all logs in $RESULTS/"
