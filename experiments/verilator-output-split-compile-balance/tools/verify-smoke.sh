#!/usr/bin/env bash
# Full smoke-output verification across every split tier.
# For each tier: clean build, record the complete smoke line (checksum + last_out),
# then run one single-TU incremental build and record the smoke line again,
# proving the binary produced after an incremental rebuild keeps the same signature.
set -euo pipefail
cd "$(dirname "$0")/.."
RESULTS=results
OUT="$RESULTS/full-smoke.log"
: > "$OUT"

TIERS=("default" "4000" "2000" "1000" "500")

for tier in "${TIERS[@]}"; do
  if [ "$tier" = "default" ]; then
    split_arg=()
  else
    split_arg=("SPLIT=$tier")
  fi

  echo "=== tier=$tier clean build smoke ===" | tee -a "$OUT"
  make distclean >/dev/null
  make "${split_arg[@]}" J="$(nproc)" >/dev/null
  make smoke | tail -1 | tee -a "$OUT"

  echo "--- tier=$tier after single-TU incremental rebuild ---" | tee -a "$OUT"
  make "${split_arg[@]}" incr J="$(nproc)" >/dev/null
  make smoke | tail -1 | tee -a "$OUT"
done

echo "=== unique smoke signatures (expect one checksum and one last_out) ===" | tee -a "$OUT"
sed -n 's/.*checksum=\(0x[0-9a-f]*\) last_out=\(0x[0-9a-f]*\)/checksum=\1 last_out=\2/p' "$OUT" \
  | sort -u | tee -a "$OUT"
