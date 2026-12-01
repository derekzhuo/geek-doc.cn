#!/usr/bin/env bash
# Generate gen/gen_params.h.
#   base    : baseline content
#   comment : comment-only change (macro values identical)
#   content : real value change (GEN_STEP 7 -> 13)
set -euo pipefail

mode="${1:-base}"
out="gen/gen_params.h"
mkdir -p gen

case "$mode" in
  base)
    comment="generated parameter header, baseline"
    step=7
    ;;
  comment)
    comment="generated parameter header, comment-only regeneration no value change"
    step=7
    ;;
  content)
    comment="generated parameter header, baseline"
    step=13
    ;;
  *)
    echo "unknown mode: $mode" >&2
    exit 2
    ;;
esac

cat > "$out" <<EOF
// $comment
#ifndef GEN_PARAMS_H
#define GEN_PARAMS_H

#define GEN_VERSION "2026.12.02"
static constexpr int GEN_STEP   = $step;
static constexpr int GEN_ROUNDS = 2000;

#endif
EOF

echo "[gen_header] mode=$mode -> $out (GEN_STEP=$step)"
