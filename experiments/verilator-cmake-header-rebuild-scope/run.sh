#!/usr/bin/env bash
# Measure how Verilator-generated C++ rebuild scope follows the Ninja
# dependency graph after three kinds of RTL change.
# Runs on macOS with cmake + Ninja + Verilator installed.
set -euo pipefail

cd "$(dirname "$0")"
ROOT=$PWD
BUILD=$ROOT/build
RESULTS=$ROOT/results.txt
ROUNDS=${ROUNDS:-5}
CLEAN_ROUNDS=${CLEAN_ROUNDS:-3}
: > "$RESULTS"

say() { printf '%s\n' "$*" | tee -a "$RESULTS"; }

now_ms() { python3 -c 'import time;print(time.time_ns()//1_000_000)'; }

median() {
  # median of space-separated integers on stdin
  python3 -c 'import sys; v=sorted(int(x) for x in sys.stdin.read().split()); n=len(v); print(v[n//2] if n%2 else (v[n//2-1]+v[n//2])//2)'
}

snapshot_hashes() {
  # per-path sha, relative paths so snapshots are comparable
  (cd "$BUILD" && find . -name "Vtop_*.cpp" -o -name "Vtop_*.h" | sort | xargs shasum)
}

count_changed() {
  # args: before_file after_file -> number of generated files whose content changed
  awk '{h[$2]=$1} END{for (p in h) {}}' "$1" >/dev/null
  awk 'NR==FNR{old[$2]=$1;next} ($2 in old) && old[$2]!=$1{n++} END{print n+0}' "$1" "$2"
}

toggle_pkg() {
  # swap commutative operands in the shared package function
  if grep -q "pkg_add = a + b;" rtl/shared_pkg.sv; then
    sed -i '' 's/pkg_add = a + b;/pkg_add = b + a;/' rtl/shared_pkg.sv
  else
    sed -i '' 's/pkg_add = b + a;/pkg_add = a + b;/' rtl/shared_pkg.sv
  fi
}

toggle_mod() {
  # rename an internal register acc <-> accum in mod_a only (behavior identical)
  if grep -q "[[:<:]]acc[[:>:]]" rtl/mod_a.sv; then
    sed -i '' 's/[[:<:]]acc[[:>:]]/accum/g' rtl/mod_a.sv
  else
    sed -i '' 's/[[:<:]]accum[[:>:]]/acc/g' rtl/mod_a.sv
  fi
}

toggle_comment() {
  # add/remove a comment line inside top_a's body
  if grep -q "TAG_COMMENT round marker" rtl/top_a.sv; then
    sed -i '' '/TAG_COMMENT round marker/d' rtl/top_a.sv
  else
    sed -i '' '/endmodule/i\
  // TAG_COMMENT round marker
' rtl/top_a.sv
  fi
}

restore_sources() {
  sed -i '' 's/pkg_add = b + a;/pkg_add = a + b;/' rtl/shared_pkg.sv
  sed -i '' 's/[[:<:]]accum[[:>:]]/acc/g' rtl/mod_a.sv
  sed -i '' '/TAG_COMMENT round marker/d' rtl/top_a.sv
}

count_edges() {
  local log=$1 kind=$2
  case "$kind" in
    generate) grep -c "Generating " "$log" || true ;;
    compile)  grep -c "Building CXX object" "$log" || true ;;
    link)     grep -c "Linking CXX executable" "$log" || true ;;
  esac
}

run_scenario() {
  local name=$1 toggle=$2
  shift 2
  local times=() gen=() comp=() link=() changed_total=0
  local before after t0 t1
  say ""
  say "== scenario: $name (${ROUNDS} toggle rounds) =="
  for r in $(seq 1 "$ROUNDS"); do
    snapshot_hashes > /tmp/hash-before-$name.txt
    "$toggle"
    t0=$(now_ms)
    ninja -C "$BUILD" -d explain > "/tmp/ninja-$name-$r.log" 2>&1
    t1=$(now_ms)
    times+=($((t1 - t0)))
    gen+=("$(count_edges "/tmp/ninja-$name-$r.log" generate)")
    comp+=("$(count_edges "/tmp/ninja-$name-$r.log" compile)")
    link+=("$(count_edges "/tmp/ninja-$name-$r.log" link)")
    snapshot_hashes > /tmp/hash-after-$name.txt
    changed_total=$((changed_total + $(count_changed /tmp/hash-before-$name.txt /tmp/hash-after-$name.txt)))
    cp "/tmp/ninja-$name-$r.log" "$ROOT/explain-$name-r$r.log"
  done
  local med
  med=$(printf '%s\n' "${times[@]}" | median)
  say "$name wall_ms_samples=\"${times[*]}\" median_ms=$med"
  say "$name edges_per_round generate=\"${gen[*]}\" compile=\"${comp[*]}\" link=\"${link[*]}\""
  say "$name generated_files_content_changed_total=$changed_total over_$ROUNDS"
  # explain reasons from the last round
  say "$name explain_reasons:"
  { grep "ninja explain:" "/tmp/ninja-$name-$ROUNDS.log" || true; } | sed 's/^/  /' | tee -a "$RESULTS" >/dev/null
  { grep "ninja explain:" "/tmp/ninja-$name-$ROUNDS.log" || true; } | head -12 | sed 's/^/  /'
  ./build/sim_a | tee -a "$RESULTS"
  ./build/sim_b | tee -a "$RESULTS"
}

# ---------- 1. clean full build ----------
say "== tool versions =="
verilator --version | tee -a "$RESULTS"
cmake --version | head -1 | tee -a "$RESULTS"
ninja --version | tee -a "$RESULTS"
c++ --version | head -1 | tee -a "$RESULTS"

clean_cfg=() clean_build=()
for r in $(seq 1 "$CLEAN_ROUNDS"); do
  rm -rf "$BUILD"
  t0=$(now_ms); cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release >/dev/null; t1=$(now_ms)
  clean_cfg+=($((t1 - t0)))
  t0=$(now_ms); ninja -C "$BUILD" >/tmp/clean-build.log 2>&1; t1=$(now_ms)
  clean_build+=($((t1 - t0)))
done
say ""
say "== clean build (rm -rf build, ${CLEAN_ROUNDS} rounds) =="
say "clean configure_ms_samples=\"${clean_cfg[*]}\" median_ms=$(printf '%s\n' "${clean_cfg[@]}" | median)"
say "clean build_ms_samples=\"${clean_build[*]}\" median_ms=$(printf '%s\n' "${clean_build[@]}" | median)"
say "clean total_edges=$(grep -c '^\[' /tmp/clean-build.log)"
say "generated_cpp_per_top=$(find "$BUILD" -path '*Vtop_a.dir*' -name 'Vtop_*.cpp' | wc -l | tr -d ' ')"

# ---------- 2. baseline checksums and no-op floor ----------
say ""
say "== baseline simulation output =="
./build/sim_a | tee -a "$RESULTS"
./build/sim_b | tee -a "$RESULTS"

noop=()
for r in $(seq 1 "$ROUNDS"); do
  t0=$(now_ms); ninja -C "$BUILD" >/tmp/noop.log 2>&1; t1=$(now_ms)
  noop+=($((t1 - t0)))
done
say "noop ninja_ms_samples=\"${noop[*]}\" median_ms=$(printf '%s\n' "${noop[@]}" | median)"
grep -q "no work to do" /tmp/noop.log && say "noop_message=\"ninja: no work to do.\""

# ---------- 3. dependency graph evidence ----------
say ""
say "== ninja edge inputs (manifest-driven dependency graph) =="
ninja -C "$BUILD" -t query CMakeFiles/sim_a.dir/Vtop_a.dir/Vtop_a.cpp | tee -a "$RESULTS" >/dev/null
ninja -C "$BUILD" -t query CMakeFiles/sim_a.dir/Vtop_a.dir/Vtop_a.cpp | sed 's/^/  sim_a: /'
ninja -C "$BUILD" -t query CMakeFiles/sim_b.dir/Vtop_b.dir/Vtop_b.cpp | tee -a "$RESULTS" >/dev/null
ninja -C "$BUILD" -t query CMakeFiles/sim_b.dir/Vtop_b.dir/Vtop_b.cpp | sed 's/^/  sim_b: /'

# ---------- 4. three change scenarios ----------
run_scenario pkg toggle_pkg
run_scenario mod_a toggle_mod
run_scenario comment toggle_comment

# ---------- 5. restore and verify ----------
restore_sources
ninja -C "$BUILD" >/tmp/restore.log 2>&1
say ""
say "== restore check =="
if git -C "$ROOT" diff --quiet -- rtl; then
  say "rtl_sources_restored=PASS (git diff empty)"
else
  say "rtl_sources_restored=FAIL"
  git -C "$ROOT" diff -- rtl | tee -a "$RESULTS"
fi
./build/sim_a | tee -a "$RESULTS"
./build/sim_b | tee -a "$RESULTS"
say "done"
