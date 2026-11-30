import fs from 'node:fs';

const faultExit = Number(process.argv[2]);
const recoveredExit = Number(process.argv[3]);
const read = (name) => fs.readFileSync(`results/${name}`, 'utf8');
const assert = (condition, message) => {
  if (!condition) throw new Error(message);
};

assert(faultExit === 1, `fault exit ${faultExit}, expected 1`);
assert(recoveredExit === 0, `recovered exit ${recoveredExit}, expected 0`);
console.log(`SIM_ASSERT run=fault expected_exit=1 actual_exit=${faultExit}`);
console.log(`SIM_ASSERT run=recovered expected_exit=0 actual_exit=${recoveredExit}`);

const expectedErrors = {
  default_before: 0,
  full_else: 0,
  full_case: 2,
  default_overwrite: 1,
};

for (const [run, file, expected] of [
  ['fault', 'fault.sim.log', expectedErrors],
  ['recovered', 'recovered.sim.log', Object.fromEntries(Object.keys(expectedErrors).map((key) => [key, 0]))],
]) {
  const log = read(file);
  const lines = log.split('\n');
  const traces = lines.filter((line) => line.startsWith('TRACE '));
  assert((log.match(/^EXHAUSTIVE vectors=16 order=op,a,b reference=independent_function$/gm) || []).length === 1,
    `${run}: missing vector declaration`);
  assert(traces.length === 16, `${run}: traces ${traces.length}, expected 16`);

  const computed = Object.fromEntries(Object.keys(expectedErrors).map((key) => [key, 0]));
  const computedMismatches = [];
  const seen = new Set();
  traces.forEach((line, index) => {
    const match = line.match(/^TRACE op=([01]{2}) a=([01]) b=([01]) expected=([01]{2}) default=([01]{2}) else=([01]{2}) case=([01]{2}) overwrite=([01]{2})$/);
    assert(match, `${run}: malformed trace ${index}: ${line}`);
    const [, op, a, b, reportedExpected] = match;
    const expectedOp = Math.floor(index / 4).toString(2).padStart(2, '0');
    const expectedA = String(Math.floor(index / 2) % 2);
    const expectedB = String(index % 2);
    assert(op === expectedOp && a === expectedA && b === expectedB,
      `${run}: trace ${index} is ${op}/${a}/${b}, expected ${expectedOp}/${expectedA}/${expectedB}`);
    const key = `${op}/${a}/${b}`;
    assert(!seen.has(key), `${run}: duplicate input ${key}`);
    seen.add(key);

    const reference = {
      '00': String(Number(a) & Number(b)),
      '01': String(Number(a) | Number(b)),
      '10': String(Number(a) ^ Number(b)),
      '11': a === '0' ? '1' : '0',
    }[op];
    const expectedValue = `${op === '11' ? '0' : '1'}${reference}`;
    assert(reportedExpected === expectedValue,
      `${run}: reference ${key} is ${reportedExpected}, expected ${expectedValue}`);

    const actualValues = {
      default_before: match[5],
      full_else: match[6],
      full_case: match[7],
      default_overwrite: match[8],
    };
    for (const [variant, actual] of Object.entries(actualValues)) {
      if (actual !== expectedValue) {
        computed[variant] += 1;
        computedMismatches.push(`MISMATCH variant=${variant} op=${op} a=${a} b=${b} actual=${actual} expected=${expectedValue}`);
      }
    }
  });

  const actualMismatches = lines.filter((line) => line.startsWith('MISMATCH '));
  assert(JSON.stringify(actualMismatches) === JSON.stringify(computedMismatches),
    `${run}: mismatch lines do not match the recomputed traces`);
  for (const [variant, count] of Object.entries(expected)) {
    assert(computed[variant] === count,
      `${run}/${variant}: recomputed errors ${computed[variant]}, expected ${count}`);
    const pattern = new RegExp(`^SUMMARY variant=${variant} vectors=16 errors=(\\d+)$`, 'm');
    const match = log.match(pattern);
    assert(match, `${run}: missing summary for ${variant}`);
    assert(Number(match[1]) === computed[variant],
      `${run}/${variant}: summary ${match[1]}, recomputed ${computed[variant]}`);
  }
  console.log(`VECTOR_ASSERT run=${run} variants=4 vectors_per_variant=16 comparisons=64 errors=${Object.values(expected).reduce((a, b) => a + b, 0)}`);
}

const faultLog = read('fault.sim.log');
const expectedFaultLines = [
  'MISMATCH variant=full_case op=11 a=0 b=0 actual=00 expected=01',
  'MISMATCH variant=full_case op=11 a=0 b=1 actual=00 expected=01',
  'MISMATCH variant=default_overwrite op=10 a=1 b=1 actual=11 expected=10',
];
for (const line of expectedFaultLines) assert(faultLog.includes(line), `missing counterexample: ${line}`);
console.log('FAULT_ASSERT full_case=2 exact missing-assignment counterexamples');
console.log('FAULT_ASSERT default_overwrite=1 exact overwritten-default counterexample');

const latchExpectations = [
  ['comb_default_before.yosys.log', 0],
  ['comb_full_else.yosys.log', 0],
  ['comb_full_case.yosys.log', 1],
  ['comb_default_overwrite.yosys.log', 0],
  ['comb_full_case_fixed.yosys.log', 0],
  ['comb_default_overwrite_fixed.yosys.log', 0],
];
for (const [file, expected] of latchExpectations) {
  const log = read(file);
  assert(log.trim().length > 0, `${file}: empty log`);
  assert((log.match(/^\d+\. Printing statistics\.$/gm) || []).length === 1,
    `${file}: missing or duplicate statistics section`);
  assert((log.match(/^\s*Number of cells:\s+\d+\s*$/gm) || []).length === 1,
    `${file}: missing or duplicate cell total`);
  assert((log.match(/^Found and reported 0 problems\.$/gm) || []).length === 1,
    `${file}: check pass did not complete cleanly`);
  assert((log.match(/^End of script\./gm) || []).length === 1,
    `${file}: missing or duplicate completion marker`);
  const matches = [...log.matchAll(/^\s*\$dlatch\s+(\d+)\s*$/gm)];
  assert(matches.length === (expected === 0 ? 0 : 1),
    `${file}: dlatch rows ${matches.length}, expected ${expected === 0 ? 0 : 1}`);
  const actual = matches.length ? Number(matches[0][1]) : 0;
  assert(actual === expected, `${file}: dlatch ${actual}, expected ${expected}`);
  console.log(`CELL_ASSERT log=${file} expected_dlatch=${expected} actual_dlatch=${actual}`);
}

console.log('RUN_PASS variants=4 vectors_per_variant=16 fault_errors=3 recovered_errors=0 latch_before=1 latch_after=0');
