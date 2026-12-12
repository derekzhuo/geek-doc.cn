import fs from 'node:fs';
import path from 'node:path';

const root = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..');
const input = path.join(root, 'results', 'bench.tsv');
const output = path.join(root, 'results', 'summary.txt');
const lines = fs.readFileSync(input, 'utf8').trimEnd().split('\n');
const headers = lines[0].split('\t');
const rows = lines.slice(1).map((line) => {
  const values = line.split('\t');
  return Object.fromEntries(headers.map((header, i) => [header, values[i]]));
});

function median(values) {
  const sorted = values.slice().sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

function range(values) {
  return `${Math.min(...values).toFixed(3)}~${Math.max(...values).toFixed(3)}`;
}

const modes = ['long', 'short', 'init'];
const out = [];
out.push(`rounds per mode: ${rows.length / modes.length}`);
for (const mode of modes) {
  const subset = rows.filter((r) => r.mode === mode);
  const resetTotal = subset.map((r) => Number(r.reset_wall_ms));
  const steady = subset.map((r) => Number(r.steady_wall_ms));
  const total = subset.map((r) => Number(r.total_wall_ms));
  const resetPerCycle = subset.map((r) => Number(r.reset_per_cycle_us));
  const steadyPerCycle = subset.map((r) => Number(r.steady_per_cycle_us));
  const rss = subset.map((r) => Number(r.max_rss_kb));
  const share = median(resetTotal) / median(total) * 100;
  out.push(`${mode}: reset_cycles=${subset[0].reset_cycles} steady_cycles=${subset[0].steady_cycles}`);
  out.push(`  reset_ms median=${median(resetTotal).toFixed(3)} (${range(resetTotal)}) share=${share.toFixed(1)}%`);
  out.push(`  steady_ms median=${median(steady).toFixed(3)} (${range(steady)})`);
  out.push(`  total_ms median=${median(total).toFixed(3)} (${range(total)})`);
  out.push(`  reset_us/cycle median=${median(resetPerCycle).toFixed(3)} steady_us/cycle median=${median(steadyPerCycle).toFixed(3)} ratio=${(median(resetPerCycle) / median(steadyPerCycle)).toFixed(2)}x`);
  out.push(`  max_rss_kb median=${median(rss).toFixed(0)} (${range(rss)})`);
}
const text = out.join('\n') + '\n';
fs.writeFileSync(output, text);
console.log(text);
