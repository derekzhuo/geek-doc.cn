// 读 bench.tsv，按模式计算中位数与区间（min~max），输出 summary.txt。
import { readFileSync, writeFileSync } from 'node:fs';

const ROOT = new URL('..', import.meta.url).pathname;
const raw = readFileSync(`${ROOT}results/bench.tsv`, 'utf8').trim().split('\n');
const header = raw[0].split('\t');
const rows = raw.slice(1).map((line) => {
  const f = line.split('\t');
  return Object.fromEntries(header.map((h, i) => [h, f[i]]));
});

const median = (xs) => {
  const s = [...xs].sort((a, b) => a - b);
  const m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
};

const groups = {};
for (const r of rows) {
  (groups[r.mode] ??= []).push(r);
}

const summary = {};
for (const [mode, rs] of Object.entries(groups)) {
  const wall = rs.map((r) => Number(r.wall_ms));
  const rss = rs.map((r) => Number(r.max_rss_kb));
  summary[mode] = {
    rounds: rs.length,
    eval_count: Number(rs[0].eval_count),
    clk_toggles: Number(rs[0].clk_toggles),
    wall_median: median(wall),
    wall_min: Math.min(...wall),
    wall_max: Math.max(...wall),
    rss_median: median(rss),
    rss_min: Math.min(...rss),
    rss_max: Math.max(...rss),
  };
}

const d = summary.dupe;
const s = summary.shared;
const lines = [
  `rounds per mode: ${d.rounds}`,
  `eval_count   dupe=${d.eval_count}  shared=${s.eval_count}  ratio=${(d.eval_count / s.eval_count).toFixed(2)}x`,
  `clk_toggles  dupe=${d.clk_toggles}  shared=${s.clk_toggles}  ratio=${(d.clk_toggles / s.clk_toggles).toFixed(2)}x`,
  `wall_ms      dupe median=${d.wall_median.toFixed(1)} (${d.wall_min.toFixed(1)}~${d.wall_max.toFixed(1)})`,
  `             shared median=${s.wall_median.toFixed(1)} (${s.wall_min.toFixed(1)}~${s.wall_max.toFixed(1)})`,
  `             speedup=${(d.wall_median / s.wall_median).toFixed(2)}x`,
  `max_rss_kb   dupe median=${d.rss_median} (${d.rss_min}~${d.rss_max})`,
  `             shared median=${s.rss_median} (${s.rss_min}~${s.rss_max})`,
  `             delta=${(d.rss_median - s.rss_median)} KB`,
];
const text = lines.join('\n') + '\n';
writeFileSync(`${ROOT}results/summary.txt`, text);
console.log(text);
