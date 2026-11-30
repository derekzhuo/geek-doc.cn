import fs from 'node:fs';

const rows = fs.readFileSync('stimulus.csv', 'utf8').trim().split(/\r?\n/).slice(1)
  .map((line) => line.split(',').map(Number));
if (rows.length !== 11) throw new Error(`expected 11 cycles, got ${rows.length}`);

const validValues = new Set([0, 1, 6, 7]);
const normalized = [];
const hex = [];
for (let cycle = 0; cycle < rows.length; cycle += 1) {
  const [id, writeAt, value] = rows[cycle];
  if (id !== cycle) throw new Error(`cycle id mismatch at ${cycle}`);
  if (writeAt !== -1 && (writeAt !== 3 || !validValues.has(value))) {
    throw new Error(`unsupported write at cycle ${cycle}`);
  }
  for (let count = 0; count < 8; count += 1) {
    const we = count === writeAt ? 1 : 0;
    const wdata = we ? value : 0;
    normalized.push(`${cycle},${count},${we},${wdata}`);
    hex.push(((we << 3) | wdata).toString(16));
  }
}
fs.mkdirSync('build', { recursive: true });
fs.writeFileSync('build/stimulus.hex', `${hex.join('\n')}\n`);
fs.writeFileSync('build/stimulus.csv', `cycle,count,wr_en,wr_data\n${normalized.join('\n')}\n`);
console.log('STIMULUS cycles=11 counts_per_cycle=8 samples=88 mid_period_count=3 values=0,1,6,7');
