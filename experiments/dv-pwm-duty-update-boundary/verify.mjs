import fs from 'node:fs';

const [immediateExit, shadowExit, faultExit] = process.argv.slice(2).map(Number);
const exits = { immediate: immediateExit, shadow: shadowExit, fault: faultExit };
const stimulus = fs.readFileSync('build/stimulus.csv', 'utf8').trim().split(/\r?\n/).slice(1)
  .map((line) => line.split(',').map(Number));
if (stimulus.length !== 88) throw new Error('stimulus must contain 88 sample rows');

function parseCsv(path, columns) {
  const lines = fs.readFileSync(path, 'utf8').trim().split(/\r?\n/);
  if (lines[0] !== columns.join(',')) throw new Error(`bad header in ${path}`);
  return lines.slice(1).map((line) => line.split(',').map(Number));
}

function model(immediate) {
  let active = 2;
  let pending = 2;
  const samples = [];
  const cycles = [];
  for (let cycle = 0; cycle < 11; cycle += 1) {
    let high = 0;
    for (let count = 0; count < 8; count += 1) {
      const [id, at, we, wdata] = stimulus[cycle * 8 + count];
      if (id !== cycle || at !== count) throw new Error('stimulus ordering changed');
      const pwm = count < active ? 1 : 0;
      samples.push([cycle, count, we, wdata, pwm]);
      high += pwm;
      if (immediate) {
        if (we) active = wdata;
      } else {
        if (count === 7) active = pending;
        if (we) pending = wdata;
      }
    }
    cycles.push([cycle, high]);
  }
  return { samples, cycles };
}

const results = {};
for (const mode of ['immediate', 'shadow', 'fault']) {
  const expected = model(mode === 'immediate');
  const samples = parseCsv(`results/${mode}-samples.csv`,
    ['cycle', 'count', 'wr_en', 'wr_data', 'expected_pwm', 'actual_pwm', 'sample_ok']);
  const cycles = parseCsv(`results/${mode}-cycles.csv`,
    ['cycle', 'expected_high', 'actual_high', 'cycle_ok']);
  if (samples.length !== 88 || cycles.length !== 11) throw new Error(`${mode}: incomplete CSV`);
  let sampleMismatches = 0;
  const failingCycles = [];
  samples.forEach((row, index) => {
    const exp = expected.samples[index];
    const prefixEqual = row.slice(0, 5).every((value, i) => value === exp[i]);
    const sampleOk = row[4] === row[5];
    if (!prefixEqual || row[6] !== (sampleOk ? 1 : 0)) {
      throw new Error(`${mode}: invalid sample row ${index + 1}`);
    }
    if (!sampleOk) sampleMismatches += 1;
  });
  cycles.forEach((row, index) => {
    const [cycle, high] = expected.cycles[index];
    const cycleOk = row[1] === row[2];
    if (row[0] !== cycle || row[1] !== high || row[3] !== (cycleOk ? 1 : 0)) {
      throw new Error(`${mode}: invalid cycle row ${index + 1}`);
    }
    if (!cycleOk) failingCycles.push(cycle);
  });
  results[mode] = { sampleMismatches, failingCycles, highs: cycles.map((row) => row[2]) };
  console.log(`MODE ${mode} raw_vvp_exit=${exits[mode]} samples=88 cycles=11 sample_mismatches=${sampleMismatches} high_mismatches=${failingCycles.length} failing_cycles=${failingCycles.join(',') || 'none'}`);
}

const expectedImmediate = [2, 5, 4, 1, 2, 6, 7, 7, 4, 0, 0];
const expectedShadow = [2, 2, 7, 1, 0, 6, 6, 7, 7, 0, 0];
if (results.immediate.highs.join(',') !== expectedImmediate.join(',')) throw new Error('immediate boundary sequence changed');
if (results.shadow.highs.join(',') !== expectedShadow.join(',')) throw new Error('shadow boundary sequence changed');
if (results.immediate.sampleMismatches !== 0 || results.shadow.sampleMismatches !== 0) throw new Error('normal mode failed');
if (results.fault.failingCycles.join(',') !== '1,2,4,6,8' || results.fault.sampleMismatches !== 12) {
  throw new Error('shadow-bypass fault did not produce the exact five cycle errors');
}
if (immediateExit !== 0 || shadowExit !== 0 || faultExit !== 1) throw new Error('unexpected raw vvp exit codes');
console.log(`BOUNDARY immediate_high=${results.immediate.highs.join(',')} shadow_high=${results.shadow.highs.join(',')}`);
console.log('VERIFY_PASS raw_vvp=0/0/1 samples_per_mode=88 cycles_per_mode=11 fault_cycles=1,2,4,6,8');
