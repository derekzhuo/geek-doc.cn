// 汇总 bench.tsv 与 sweep.tsv：中位数、min~max 区间、loop/flat 比值。
import { readFileSync, writeFileSync, existsSync } from 'node:fs';

const ROOT = new URL('..', import.meta.url).pathname;
const median = (xs) => {
  const a = [...xs].sort((x, y) => x - y);
  const m = a.length >> 1;
  return a.length % 2 ? a[m] : (a[m - 1] + a[m]) / 2;
};
const fmt = (x) => (Math.abs(x) >= 100 ? x.toFixed(1) : x.toFixed(3));

const rows = readFileSync(`${ROOT}results/bench.tsv`, 'utf8')
  .trim().split('\n').slice(1).map((l) => l.split('\t'));
const modes = [...new Set(rows.map((r) => r[0]))];

const lines = [];
lines.push('mode\tn_rounds\twall_ms_median\twall_ms_range\tns_per_cycle_median\trss_kb_median');
const summary = {};
for (const m of modes) {
  const rs = rows.filter((r) => r[0] === m);
  const wall = rs.map((r) => Number(r[4]));
  const ns = rs.map((r) => Number(r[5]));
  const rss = rs.map((r) => Number(r[6]));
  summary[m] = {
    wallMed: median(wall), nsMed: median(ns), rssMed: median(rss),
    wallMin: Math.min(...wall), wallMax: Math.max(...wall),
  };
  lines.push(`${m}\t${rs.length}\t${fmt(summary[m].wallMed)}\t` +
    `${fmt(summary[m].wallMin)}~${fmt(summary[m].wallMax)}\t` +
    `${fmt(summary[m].nsMed)}\t${summary[m].rssMed}`);
}
if (summary.loop && summary.flat) {
  lines.push('');
  lines.push(`loop/flat wall ratio = ${(summary.loop.wallMed / summary.flat.wallMed).toFixed(2)}x`);
  lines.push(`loop/flat ns_per_cycle ratio = ${(summary.loop.nsMed / summary.flat.nsMed).toFixed(2)}x`);
}

for (const sweepPath of [`${ROOT}results/sweep-held.tsv`, `${ROOT}results/sweep-cycle.tsv`]) {
  if (!existsSync(sweepPath)) continue;
  const srows = readFileSync(sweepPath, 'utf8').trim().split('\n').slice(1)
    .map((l) => l.split('\t'));
  lines.push('');
  lines.push(`# ${sweepPath.split('/').pop()}`);
  lines.push('N\tloop_ns_per_cycle\tflat_ns_per_cycle\tloop/flat');
  for (const n of [...new Set(srows.map((r) => r[0]))]) {
    const lo = srows.find((r) => r[0] === n && r[1] === 'loop');
    const fl = srows.find((r) => r[0] === n && r[1] === 'flat');
    lines.push(`${n}\t${lo[4]}\t${fl[4]}\t${(Number(lo[4]) / Number(fl[4])).toFixed(2)}x`);
  }
}

const out = lines.join('\n') + '\n';
process.stdout.write(out);
writeFileSync(`${ROOT}results/summary.txt`, out);
