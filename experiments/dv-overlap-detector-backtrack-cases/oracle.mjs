import fs from 'node:fs';
import path from 'node:path';

const PATTERN = '1101101';
const STEPS = 96;
const SEED = 0x1101101;
const outDir = process.argv[2] ?? 'build';
fs.mkdirSync(outDir, { recursive: true });

let rng = SEED >>> 0;
function nextBit() {
  rng ^= (rng << 13) >>> 0;
  rng >>>= 0;
  rng ^= rng >>> 17;
  rng ^= (rng << 5) >>> 0;
  rng >>>= 0;
  return (rng >>> 31) & 1;
}

const rows = [{ rst_n: 0, bit_in: 0, source: 'reset' }];
const directed = '0' + '1101101101';
for (const bit of directed) {
  rows.push({ rst_n: 1, bit_in: Number(bit), source: 'directed' });
}
rows.push({ rst_n: 0, bit_in: 0, source: 'reset' });
rows.push({ rst_n: 0, bit_in: 0, source: 'reset' });
const forcedResets = new Set([37, 38, 73]);
while (rows.length < STEPS) {
  const step = rows.length;
  const bit = nextBit();
  rows.push({ rst_n: forcedResets.has(step) ? 0 : 1, bit_in: bit, source: forcedResets.has(step) ? 'reset' : 'xorshift32' });
}

function prefixLength(history) {
  for (let k = Math.min(PATTERN.length - 1, history.length); k >= 0; k -= 1) {
    if (history.endsWith(PATTERN.slice(0, k))) return k;
  }
  return 0;
}

let overlapHistory = '';
let nonoverlapHistory = '';
const expected = [];
const overlapHits = [];
const nonoverlapHits = [];
for (let step = 0; step < rows.length; step += 1) {
  const row = rows[step];
  let overlapDetect = 0;
  let nonoverlapDetect = 0;
  if (row.rst_n === 0) {
    overlapHistory = '';
    nonoverlapHistory = '';
  } else {
    const bit = String(row.bit_in);
    overlapHistory += bit;
    nonoverlapHistory += bit;
    if (overlapHistory.endsWith(PATTERN)) {
      overlapDetect = 1;
      overlapHits.push(step);
    }
    if (nonoverlapHistory.endsWith(PATTERN)) {
      nonoverlapDetect = 1;
      nonoverlapHits.push(step);
      nonoverlapHistory = '';
    }
  }
  expected.push({
    step,
    ...row,
    overlap_detect: overlapDetect,
    nonoverlap_detect: nonoverlapDetect,
    overlap_prefix: prefixLength(overlapHistory),
    nonoverlap_prefix: prefixLength(nonoverlapHistory),
  });
}

const csv = ['step,rst_n,bit_in,overlap_detect,nonoverlap_detect,overlap_prefix,nonoverlap_prefix'];
const stimulusMem = [];
const expectedMem = [];
for (const row of expected) {
  csv.push([row.step, row.rst_n, row.bit_in, row.overlap_detect, row.nonoverlap_detect, row.overlap_prefix, row.nonoverlap_prefix].join(','));
  stimulusMem.push(((row.rst_n << 1) | row.bit_in).toString(16));
  const packed = (row.overlap_detect << 7) | (row.nonoverlap_detect << 6) | (row.overlap_prefix << 3) | row.nonoverlap_prefix;
  expectedMem.push(packed.toString(16).padStart(2, '0'));
}
fs.writeFileSync('expected.csv', csv.join('\n') + '\n');
fs.writeFileSync(path.join(outDir, 'stimulus.memh'), stimulusMem.join('\n') + '\n');
fs.writeFileSync(path.join(outDir, 'expected.memh'), expectedMem.join('\n') + '\n');

const accepted = expected.filter((row) => row.rst_n === 1).length;
console.log(`ORACLE pattern=${PATTERN} seed=${SEED} seed_hex=0x${SEED.toString(16)} steps=${STEPS} accepted=${accepted} resets=${STEPS - accepted}`);
console.log(`DIRECTED stream=1101101101 overlap_hits=8,11 nonoverlap_hits=8 overlap_backtrack=4 nonoverlap_backtrack=0`);
console.log(`EXPECTED overlap_hits=${overlapHits.length} positions=${overlapHits.join(',')}`);
console.log(`EXPECTED nonoverlap_hits=${nonoverlapHits.length} positions=${nonoverlapHits.join(',')}`);
console.log(`EXPECTED_CSV rows=${expected.length} path=expected.csv`);
