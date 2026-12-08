#!/usr/bin/env bash
# Re-run the experiment from a clean work/ tree and assert every claim the
# article makes. Exits non-zero with VERIFY FAILED on the first broken claim.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p work

bash run.sh > work/verify-run.log 2>&1
cat work/verify-run.log

get() { awk -F '\t' -v k="$1" '$1==k {print $2; exit}' matrix.tsv; }
fail=0
check() {
  if [ "$1" = "$2" ]; then
    echo "PASS: $3 = $1"
  else
    echo "FAIL: $3 expected [$2] got [$1]"
    fail=$((fail + 1))
  fi
}

w=$(get workers)
ca=$(get schemeA_compile_count)
cb=$(get schemeB_compile_count)
ta=$(get schemeA_total_compile_ms)
tb=$(get schemeB_total_compile_ms)
literal=$(get seed_literal_lines_in_elf)
distinct=$(get distinct_run_outputs)
mismatch=$(get cross_scheme_mismatch)
hb=$(get sha256_before)
hd=$(get sha256_during)
ha=$(get sha256_after)

check "$w" 4 "worker count"
check "$ca" 4 "private-scheme compile count"
check "$cb" 1 "shared-scheme compile count"
check "$literal" 0 "seed literals baked into ELF"
check "$distinct" 4 "distinct outputs for distinct seeds"
check "$mismatch" 0 "private vs shared result mismatch"
check "$hb" "$hd" "sha256 stable during concurrent execution (before vs during)"
check "$hd" "$ha" "sha256 stable during concurrent execution (during vs after)"

# Four private compiles must cost clearly more than one shared compile.
# A 2x floor is deliberately loose: scheduler jitter moves the exact ratio,
# the compile-count gap (4 vs 1) is the load-bearing invariant.
if [ "$ta" -ge $((tb * 2)) ]; then
  echo "PASS: private compile time ${ta}ms >= 2x shared ${tb}ms"
else
  echo "FAIL: private compile time ${ta}ms < 2x shared ${tb}ms"
  fail=$((fail + 1))
fi

# The shared artifact must be read-only (555: r-x, no write bit).
perm=$(stat -c '%a' work/shared/app)
if [ "$perm" = "555" ]; then
  echo "PASS: shared ELF permission $perm"
else
  echo "FAIL: shared ELF permission expected 555 got $perm"
  fail=$((fail + 1))
fi

# Every run line must be a well-formed SEED/CHECK pair.
bad=$(grep -L '^SEED=[0-9]\+ CHECK=[0-9a-f]\{16\}$' work/shared/run-w*.out | wc -l | tr -d ' ')
check "$bad" 0 "malformed shared run output files"

if [ "$fail" -eq 0 ]; then
  echo "VERIFY ALL-OK"
else
  echo "VERIFY FAILED ($fail)"
  exit 1
fi
