#!/usr/bin/env bash
set -euo pipefail
log="${1:?usage: overview.sh results/benchmark.log}"
awk '
/^(COMMAND|START_UTC|SYSTEM|KERNEL|ARCH|CPU_MODEL|COMPILER|CPU_VISIBLE|LOAD_BEFORE)/ { print }
/^PASS dynamic_array/ { print }
/^SANITIZE_ALL_PASS/ { print }
/^CLOCK_RESOLUTION_NS[ =]/ && !clock_printed { print; clock_printed=1 }
/^TIMER / { print }
/^RESULT / { print }
/^(TIMELINE_BASELINE|TIMELINE_MAX_EXPANSION|CUMULATIVE_FINAL|CHECKSUMS|END_UTC)/ { print }
' "$log"
