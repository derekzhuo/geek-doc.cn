#!/usr/bin/env bash
# Compare per-worker private builds with a single prebuilt read-only ELF.
# Outputs evidence under work/ (git-ignored) and a tracked matrix.tsv summary.
set -euo pipefail

cd "$(dirname "$0")"
ROOT="$PWD"
WORK="$ROOT/work"
W=4
SEEDS=(1001 2002 3003 4004)
CXXFLAGS="-std=c++17 -O2 -pipe"

now_ns() { date +%s%N; }
elapsed_ms() { echo $(( ($2 - $1) / 1000000 )); }

mkdir -p "$WORK"
rm -rf "$WORK"/private-w* "$WORK"/shared
mkdir -p "$WORK/shared"

echo "== environment =="
g++ --version | head -1
uname -srm
echo "workers=$W seeds=${SEEDS[*]}"
echo

# ---- Scheme A: every worker privately compiles its own copy ---------------
echo "== scheme A: per-worker private build =="
compile_a=0
time_a=0
for i in $(seq 0 $((W - 1))); do
  d="$WORK/private-w$i"
  mkdir -p "$d"
  cp "$ROOT/src/app.cpp" "$d/app.cpp"
  start=$(now_ns)
  g++ $CXXFLAGS "$d/app.cpp" -o "$d/app"
  end=$(now_ns)
  ms=$(elapsed_ms "$start" "$end")
  time_a=$((time_a + ms))
  compile_a=$((compile_a + 1))
  echo "MARK private-w$i compile_ms=$ms"
done
echo "MARK schemeA compile_count=$compile_a total_compile_ms=$time_a"
for i in $(seq 0 $((W - 1))); do
  "$WORK/private-w$i/app" "${SEEDS[$i]}" | tee "$WORK/private-w$i.out"
done
echo

# ---- Scheme B: compile once, share one read-only ELF ----------------------
echo "== scheme B: single prebuilt shared read-only ELF =="
start=$(now_ns)
g++ $CXXFLAGS "$ROOT/src/app.cpp" -o "$WORK/shared/app"
end=$(now_ns)
time_b=$(elapsed_ms "$start" "$end")
compile_b=1
chmod 555 "$WORK/shared/app"
echo "MARK schemeB compile_count=$compile_b total_compile_ms=$time_b"
ls -l "$WORK/shared/app"

hash_before=$(sha256sum "$WORK/shared/app" | awk '{print $1}')
pids=()
for i in $(seq 0 $((W - 1))); do
  "$WORK/shared/app" "${SEEDS[$i]}" > "$WORK/shared/run-w$i.out" &
  pids+=("$!")
done
# Hash the ELF while the workers are concurrently reading/executing it.
hash_during=$(sha256sum "$WORK/shared/app" | awk '{print $1}')
for p in "${pids[@]}"; do wait "$p"; done
hash_after=$(sha256sum "$WORK/shared/app" | awk '{print $1}')
for i in $(seq 0 $((W - 1))); do cat "$WORK/shared/run-w$i.out"; done
echo "MARK sha256 before=$hash_before"
echo "MARK sha256 during=$hash_during"
echo "MARK sha256 after=$hash_after"
echo

# ---- Seed must be a run-time argument, never baked into the binary --------
literal=0
for s in "${SEEDS[@]}"; do
  hit=$(strings "$WORK/shared/app" | grep -cx "$s" || true)
  literal=$((literal + hit))
done
echo "MARK seed_literal_lines_in_elf=$literal"
echo

# ---- Cross-check: same seed gives identical results on both schemes -------
mismatch=0
for i in $(seq 0 $((W - 1))); do
  a=$(cat "$WORK/private-w$i.out")
  b=$(cat "$WORK/shared/run-w$i.out")
  echo "MARK w$i private=[$a] shared=[$b]"
  [ "$a" = "$b" ] || mismatch=$((mismatch + 1))
done
distinct=$(cat "$WORK"/shared/run-w*.out | sort -u | wc -l | tr -d ' ')
echo "MARK distinct_run_outputs=$distinct mismatch=$mismatch"
echo

# ---- Tracked summary -------------------------------------------------------
{
  printf "metric\tvalue\n"
  printf "workers\t%s\n" "$W"
  printf "seeds\t%s\n" "${SEEDS[*]}"
  printf "schemeA_compile_count\t%s\n" "$compile_a"
  printf "schemeA_total_compile_ms\t%s\n" "$time_a"
  printf "schemeB_compile_count\t%s\n" "$compile_b"
  printf "schemeB_total_compile_ms\t%s\n" "$time_b"
  printf "seed_literal_lines_in_elf\t%s\n" "$literal"
  printf "distinct_run_outputs\t%s\n" "$distinct"
  printf "cross_scheme_mismatch\t%s\n" "$mismatch"
  printf "sha256_before\t%s\n" "$hash_before"
  printf "sha256_during\t%s\n" "$hash_during"
  printf "sha256_after\t%s\n" "$hash_after"
} > "$ROOT/matrix.tsv"
echo "wrote matrix.tsv"
