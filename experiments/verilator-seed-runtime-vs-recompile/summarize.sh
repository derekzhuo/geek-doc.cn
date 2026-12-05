#!/usr/bin/env bash
# 读取 results/latest/measurements.tsv，输出中位数、跨模式 checksum 核对与 N 种子成本模型。
set -euo pipefail
cd "$(dirname "$0")"
TSV="results/latest/measurements.tsv"
echo "input: $TSV"
python3 - "$TSV" <<'EOF'
import csv, statistics, sys
rows = list(csv.DictReader(open(sys.argv[1]), delimiter='\t'))
def med(xs): return statistics.median(xs)
rt_comp = [float(r['wall_s']) for r in rows if r['mode'] == 'RUNTIME' and r['phase'] == 'compile']
rc_comp = [float(r['wall_s']) for r in rows if r['mode'] == 'RECOMPILE' and r['phase'] == 'compile']
rt_run  = [float(r['wall_s']) for r in rows if r['mode'] == 'RUNTIME' and r['phase'] == 'run']
rc_run  = [float(r['wall_s']) for r in rows if r['mode'] == 'RECOMPILE' and r['phase'] == 'run']
rt_rss  = [int(r['maxrss_kb']) for r in rows if r['mode'] == 'RUNTIME' and r['phase'] == 'run']
rc_rss  = [int(r['maxrss_kb']) for r in rows if r['mode'] == 'RECOMPILE' and r['phase'] == 'run']
print('RUNTIME    compile median wall %.2f s (n=%d)' % (med(rt_comp), len(rt_comp)))
print('RECOMPILE  compile median wall %.2f s (n=%d, range %.2f-%.2f)' % (med(rc_comp), len(rc_comp), min(rc_comp), max(rc_comp)))
print('RUNTIME    run median %.3f s (n=%d)' % (med(rt_run), len(rt_run)))
print('RECOMPILE  run median %.3f s (n=%d, range %.3f-%.3f)' % (med(rc_run), len(rc_run), min(rc_run), max(rc_run)))
print('run max RSS median: RUNTIME %d KB / RECOMPILE %d KB' % (med(rt_rss), med(rc_rss)))
cks = {}
for r in rows:
    if r['phase'] == 'run':
        cks.setdefault((r['mode'], r['seed']), set()).add(r['checksum'])
seeds = sorted({r['seed'] for r in rows if r['phase'] == 'run'}, key=int)
all_match = True
for s in seeds:
    a, b = cks[('RUNTIME', s)], cks[('RECOMPILE', s)]
    same = a == b and len(a) == 1
    all_match &= same
    print('seed %-2s runtime=%s recompile=%s %s' % (s, list(a)[0], list(b)[0], 'MATCH' if same else 'DIFF'))
distinct = {list(v)[0] for v in cks.values()}
print('cross-mode all match: %s; distinct checksums across %d seeds: %d' % (all_match, len(seeds), len(distinct)))
c_rt, c_rc, r_rt, r_rc = med(rt_comp), med(rc_comp), med(rt_run), med(rc_run)
for n in (1, 2, 4, 8, 16, 32):
    t_rt = c_rt + n * r_rt
    t_rc = n * c_rc + n * r_rc
    print('N=%2d runtime %.2f s | recompile %.2f s | ratio %.2fx' % (n, t_rt, t_rc, t_rc / t_rt))
EOF
