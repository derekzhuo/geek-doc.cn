import fs from 'node:fs';

const [logPath, nText, mode] = process.argv.slice(2);
if (!logPath || !nText || !['normal', 'mutant'].includes(mode)) {
  console.error('usage: node verify.mjs <simulation.log> <N> <normal|mutant>');
  process.exit(2);
}

const N = Number(nText);
if (!Number.isInteger(N) || N < 1) {
  console.error(`invalid N: ${nText}`);
  process.exit(2);
}

let text;
try {
  text = fs.readFileSync(logPath, 'utf8');
} catch (error) {
  console.error(`VERIFY_FAIL cannot read ${logPath}: ${error.message}`);
  process.exit(2);
}
if (text.trim().length === 0) {
  console.error(`VERIFY_FAIL empty log: ${logPath}`);
  process.exit(1);
}

const lines = text.split(/\r?\n/);
const malformed = lines.filter((line) => line.startsWith('TRACE') &&
  !/^TRACE cycle=\d+ cell=\d+ q=[01xXzZ]$/.test(line));
if (malformed.length > 0) {
  console.error(`VERIFY_FAIL malformed trace: ${malformed[0]}`);
  process.exit(1);
}

const traces = lines.filter((line) => line.startsWith('TRACE ')).map((line) => {
  const match = line.match(/^TRACE cycle=(\d+) cell=(\d+) q=([01xXzZ])$/);
  return { cycle: Number(match[1]), cell: Number(match[2]), q: match[3] };
});
const cycleCount = N + 5;
const expectedCount = N * cycleCount;
if (traces.length !== expectedCount) {
  console.error(`VERIFY_FAIL trace count actual=${traces.length} expected=${expectedCount}`);
  process.exit(1);
}

const actual = new Map();
for (const trace of traces) {
  const key = `${trace.cycle}/${trace.cell}`;
  if (trace.cycle < 0 || trace.cycle >= cycleCount || trace.cell < 0 || trace.cell >= N) {
    console.error(`VERIFY_FAIL out-of-range trace ${key}`);
    process.exit(1);
  }
  if (actual.has(key)) {
    console.error(`VERIFY_FAIL duplicate trace ${key}`);
    process.exit(1);
  }
  actual.set(key, trace.q);
}

const correctExpected = (cycle, cell) => cycle === cell ? '1' : '0';
const mutantExpected = (cycle, cell) => cycle === Math.floor(cell / 2) ? '1' : '0';
const correctMismatches = [];
const modelMismatches = [];

for (let cycle = 0; cycle < cycleCount; cycle += 1) {
  for (let cell = 0; cell < N; cell += 1) {
    const key = `${cycle}/${cell}`;
    const q = actual.get(key);
    if (q === undefined) {
      console.error(`VERIFY_FAIL missing trace ${key}`);
      process.exit(1);
    }
    if (q !== correctExpected(cycle, cell)) {
      correctMismatches.push(`${key}:expected${correctExpected(cycle, cell)}:actual${q}`);
    }
    const selectedModel = mode === 'normal' ? correctExpected : mutantExpected;
    if (q !== selectedModel(cycle, cell)) {
      modelMismatches.push(`${key}:expected${selectedModel(cycle, cell)}:actual${q}`);
    }
  }
}

if (mode === 'normal') {
  if (correctMismatches.length !== 0) {
    console.error(`VERIFY_FAIL normal mismatches=${correctMismatches.length} first=${correctMismatches[0]}`);
    process.exit(1);
  }
  console.log(`VERIFY_PASS mode=normal N=${N} traces=${expectedCount} mismatches=0`);
} else {
  const required = [];
  for (let cycle = 0; cycle < cycleCount; cycle += 1) {
    for (let cell = 0; cell < N; cell += 1) {
      const expected = correctExpected(cycle, cell);
      const faulty = mutantExpected(cycle, cell);
      if (expected !== faulty) {
        required.push(`${cycle}/${cell}:expected${expected}:actual${faulty}`);
      }
    }
  }
  const exactFault = correctMismatches.length === required.length &&
    correctMismatches.every((value, index) => value === required[index]);
  if (!exactFault || modelMismatches.length !== 0) {
    console.error(`VERIFY_FAIL wrong fault signature correct_mismatches=${correctMismatches.length} model_mismatches=${modelMismatches.length}`);
    process.exit(1);
  }
  console.log(`VERIFY_PASS mode=mutant N=${N} traces=${expectedCount} expected_mismatches=${required.length} first=cycle0/cell1`);
}
