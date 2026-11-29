import fs from 'node:fs';
import assert from 'node:assert/strict';
import { CONFIGS, configTraces, hex4, popcount16, ringRows } from './model.mjs';

const [mode, exitText, logPath, seedsCsvPath, ringsCsvPath] = process.argv.slice(2);
assert.ok(['normal', 'fault', 'recovery'].includes(mode), 'unknown mode');
const faulty = mode === 'fault';
const expectedExit = faulty ? 1 : 0;
assert.equal(Number(exitText), expectedExit, `${mode}: wrong raw vvp exit`);

function buildExpected(mode) {
  const lines = [];
  const seedRows = ['config,seed,first_repeat,transient,period,ring_id,cycle_mask,visited_mask,path'];
  const ringCsvRows = ['config,ring_id,period,members,cycle_mask'];
  const scopes = mode === 'fault' ? ['primitive'] : ['primitive', 'nonprimitive'];
  let errors = 0;
  let stateChecks = 0;
  let seedChecks = 0;
  lines.push(`CONFIG scope=${mode === 'fault' ? 'primitive' : 'all'} configs=${scopes.length} seeds_per_config=16 width=4 max_steps=16`);

  for (const displayedConfig of scopes) {
    const actualConfig = faulty ? 'nonprimitive' : displayedConfig;
    const referenceConfig = displayedConfig;
    const actualTraces = configTraces(actualConfig);
    const referenceTraces = configTraces(referenceConfig);
    const seenRings = new Set();
    let errorsBefore = errors;
    let maxPeriod = 0;
    let nonzeroRings = 0;

    for (let seed = 0; seed < 16; seed++) {
      const actual = actualTraces[seed];
      const reference = referenceTraces[seed];
      for (let step = 0; step < actual.statesWithRepeat.length; step++) {
        const actualState = actual.statesWithRepeat[step];
        const expectedState = reference.statesWithRepeat[step] ?? 0;
        stateChecks++;
        lines.push(`STATE config=${displayedConfig} seed=${seed} step=${step} value=${actualState}`);
        if (actualState !== expectedState) {
          errors++;
          lines.push(`MISMATCH config=${displayedConfig} seed=${seed} step=${step} field=state expected=${expectedState} actual=${actualState}`);
        }
      }
      const fields = [
        ['first_repeat', reference.firstRepeat, actual.firstRepeat, false],
        ['transient', reference.transient, actual.transient, false],
        ['period', reference.period, actual.period, false],
        ['ring_id', reference.ringId, actual.ringId, false],
        ['cycle_mask', reference.cycleMask, actual.cycleMask, true],
        ['visited_mask', reference.visitedMask, actual.visitedMask, true]
      ];
      for (const [field, expected, observed, isMask] of fields) {
        seedChecks++;
        if (expected !== observed) {
          errors++;
          lines.push(`MISMATCH config=${displayedConfig} seed=${seed} field=${field} expected=${isMask ? hex4(expected) : expected} actual=${isMask ? hex4(observed) : observed}`);
        }
      }
      const path = actual.path.map(value => value.toString(16)).join(';');
      lines.push(`SEED config=${displayedConfig} seed=${seed} first_repeat=${actual.firstRepeat} transient=${actual.transient} period=${actual.period} ring_id=${actual.ringId} cycle_mask=${hex4(actual.cycleMask)} visited_mask=${hex4(actual.visitedMask)} path=${path}`);
      seedRows.push(`${displayedConfig},${seed},${actual.firstRepeat},${actual.transient},${actual.period},${actual.ringId},${hex4(actual.cycleMask)},${hex4(actual.visitedMask)},${path}`);
      if (!seenRings.has(actual.ringId)) {
        seenRings.add(actual.ringId);
        const members = popcount16(actual.cycleMask);
        if (actual.ringId !== 0) nonzeroRings++;
        lines.push(`RING config=${displayedConfig} id=${actual.ringId} period=${actual.period} members=${members} mask=${hex4(actual.cycleMask)}`);
        ringCsvRows.push(`${displayedConfig},${actual.ringId},${actual.period},${members},${hex4(actual.cycleMask)}`);
      }
      if (seed !== 0) maxPeriod = Math.max(maxPeriod, actual.period);
    }
    lines.push(`CONFIG_SUMMARY config=${displayedConfig} seeds=16 nonzero_rings=${nonzeroRings} rings=${seenRings.size} max_period=${maxPeriod} errors=${errors - errorsBefore}`);
  }
  const testLine = errors === 0
    ? `TEST_PASS scope=all configs=2 seeds=32 state_checks=${stateChecks} seed_checks=${seedChecks} errors=0`
    : `TEST_FAIL scope=primitive configs=1 seeds=16 state_checks=${stateChecks} seed_checks=${seedChecks} errors=${errors}`;
  lines.push(testLine);
  return { lines, seedsCsv: `${seedRows.join('\n')}\n`, ringsCsv: `${ringCsvRows.join('\n')}\n`, errors, stateChecks, seedChecks, ringCount: ringCsvRows.length - 1 };
}

const expected = buildExpected(mode);
const text = fs.readFileSync(logPath, 'utf8');
assert.ok(text.length > 0, 'empty simulation log');
const actualLines = text.trimEnd().split('\n');
const fatalIndex = actualLines.findIndex(line => line.startsWith('FATAL:'));
const coreLines = (fatalIndex >= 0 ? actualLines.slice(0, fatalIndex) : actualLines)
  .filter(line => !/\$finish called at /.test(line));
assert.deepEqual(coreLines, expected.lines, `${mode}: complete mathematical reference/log mismatch`);
if (faulty) {
  assert.ok(fatalIndex >= 0, 'fault run lacks fatal diagnostic');
  assert.match(actualLines[fatalIndex], /polynomial reference mismatch/);
} else {
  assert.equal(fatalIndex, -1, 'passing run unexpectedly contains fatal');
}
assert.equal(fs.readFileSync(seedsCsvPath, 'utf8'), expected.seedsCsv, `${mode}: seed CSV mismatch`);
assert.equal(fs.readFileSync(ringsCsvPath, 'utf8'), expected.ringsCsv, `${mode}: ring CSV mismatch`);

// Independently audit the nonzero-state partition, not only the formatted output.
for (const configName of Object.keys(CONFIGS)) {
  const traces = configTraces(configName).slice(1);
  assert.equal(new Set(traces.map(trace => trace.seed)).size, 15, `${configName}: duplicate/missing seed`);
  const union = traces.reduce((mask, trace) => mask | (1 << trace.seed), 0);
  assert.equal(union, 0xfffe, `${configName}: incomplete nonzero space`);
  const rings = ringRows(configName).filter(ring => ring.ringId !== 0);
  assert.equal(rings.reduce((sum, ring) => sum + ring.members, 0), 15);
  let combined = 0;
  for (const ring of rings) {
    assert.equal(combined & ring.cycleMask, 0, `${configName}: overlapping rings`);
    combined |= ring.cycleMask;
  }
  assert.equal(combined, 0xfffe, `${configName}: ring hole`);
  for (const trace of traces) {
    assert.equal(trace.transient, 0, `${configName}: unexpected transient`);
    assert.equal(trace.visitedMask, trace.cycleMask, `${configName}: visited/cycle set mismatch`);
  }
  if (configName === 'primitive') {
    assert.equal(rings.length, 1);
    assert.equal(rings[0].period, 15);
    assert.equal(rings[0].members, 15);
  } else {
    assert.deepEqual(rings.map(ring => ring.period).sort((a, b) => b - a), [7, 7, 1]);
    assert.deepEqual(rings.map(ring => ring.members).sort((a, b) => b - a), [7, 7, 1]);
  }
}

console.log(`CHECK_OK mode=${mode} raw_exit=${expectedExit} seeds=${mode === 'fault' ? 16 : 32} state_checks=${expected.stateChecks} seed_checks=${expected.seedChecks} rings=${expected.ringCount} errors=${expected.errors}`);
