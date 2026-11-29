import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import assert from 'node:assert/strict';

const header = 'id,phase,load,en,stimulus,actual_before,actual_after,expected_after,high_en_sample,tc_sample,high_flip_expected,high_flip_actual,q_match,row_ok';
const hex2 = (value) => value.toString(16).padStart(2, '0');

function parseStimulus(path) {
  const lines = readFileSync(path, 'utf8').trim().split('\n');
  assert.equal(lines[0], 'id,phase,name,load,en,value');
  return lines.slice(1).map((line) => {
    const [id, phase, name, load, en, value] = line.split(',');
    return {
      id: Number(id), phase, name,
      load: Number(load), en: Number(en),
      value: Number.parseInt(value, 16),
    };
  });
}

function advance(q, row, mode) {
  if (row.load) return row.value;
  if (!row.en) return q;
  const oldLow = q & 0x0f;
  const oldHigh = (q >> 4) & 0x0f;
  const low = (oldLow + 1) & 0x0f;
  const carryAt = mode === 'early' ? 0x0e : 0x0f;
  const high = oldLow === carryAt ? (oldHigh + 1) & 0x0f : oldHigh;
  return (high << 4) | low;
}

function makeRows(stimulus, mode) {
  let actual = 0;
  let reference = 0;
  return stimulus.map((row) => {
    const actualBefore = actual;
    const referenceBefore = reference;
    const beforeLow = actualBefore & 0x0f;
    const beforeHigh = (actualBefore >> 4) & 0x0f;
    const referenceLow = referenceBefore & 0x0f;
    const referenceHigh = (referenceBefore >> 4) & 0x0f;
    const highEnable = row.en && beforeLow === (mode === 'early' ? 0x0e : 0x0f);
    const terminalCount = row.en && beforeLow === 0x0f && beforeHigh === 0x0f;
    const expectedHighFlip = Boolean(!row.load && row.en && referenceLow === 0x0f);

    actual = advance(actualBefore, row, mode);
    reference = advance(referenceBefore, row, 'correct');
    const actualHighFlip = ((actualBefore >> 4) !== (actual >> 4));
    const highFlipOk = row.load || actualHighFlip === expectedHighFlip;
    const qMatch = actual === reference;
    const rowOk = qMatch && highFlipOk;

    return {
      id: row.id,
      phase: row.phase,
      load: row.load,
      en: row.en,
      stimulus: hex2(row.value),
      actual_before: hex2(actualBefore),
      actual_after: hex2(actual),
      expected_after: hex2(reference),
      high_en_sample: Number(highEnable),
      tc_sample: Number(terminalCount),
      high_flip_expected: Number(expectedHighFlip),
      high_flip_actual: Number(actualHighFlip),
      q_match: Number(qMatch),
      row_ok: Number(rowOk),
      reference_before: hex2(referenceBefore),
      reference_high_before: referenceHigh,
      high_flip_ok: Number(highFlipOk),
    };
  });
}

function serialize(rows) {
  const fields = header.split(',');
  return `${[header, ...rows.map((row) => fields.map((field) => row[field]).join(','))].join('\n')}\n`;
}

function parseActual(path) {
  const lines = readFileSync(path, 'utf8').trim().split('\n');
  assert.equal(lines[0], header, `${path}: CSV header differs`);
  return lines.slice(1).map((line) => {
    const values = line.split(',');
    const row = {};
    header.split(',').forEach((field, index) => {
      row[field] = values[index];
    });
    for (const field of ['id', 'load', 'en', 'high_en_sample', 'tc_sample',
      'high_flip_expected', 'high_flip_actual', 'q_match', 'row_ok']) {
      row[field] = Number(row[field]);
    }
    return row;
  });
}

function comparable(row) {
  const copy = { ...row };
  for (const field of ['id', 'load', 'en', 'high_en_sample', 'tc_sample',
    'high_flip_expected', 'high_flip_actual', 'q_match', 'row_ok']) {
    copy[field] = String(copy[field]);
  }
  return copy;
}

function compareRows(actual, expected, label) {
  assert.equal(actual.length, 277, `${label}: row count`);
  const fields = header.split(',');
  actual.forEach((row, index) => {
    const expectedRow = comparable(expected[index]);
    assert.equal(String(row.id), String(index + 1), `${label}: non-contiguous id`);
    for (const field of fields) {
      assert.equal(String(row[field]), String(expectedRow[field]),
        `${label}: id=${index + 1} field=${field}`);
    }
  });
}

const args = process.argv.slice(2);
if (args[0] === '--write-expected') {
  const [, stimulusPath, outputPath] = args;
  const rows = makeRows(parseStimulus(stimulusPath), 'correct');
  writeFileSync(outputPath, serialize(rows));
  console.log(`EXPECTED_MODEL rows=${rows.length} modulus=256 independent=node`);
  process.exit(0);
}

const [stimulusPath, resultDir, normalRc, faultRc, recoveryRc,
  expectedDiffRc, recoveryCsvCmpRc, recoveryLogCmpRc] = args;
assert.deepEqual(
  [normalRc, faultRc, recoveryRc, expectedDiffRc, recoveryCsvCmpRc, recoveryLogCmpRc].map(Number),
  [0, 1, 0, 0, 0, 0],
  'raw vvp exits or full-file comparisons differ from the required 0/1/0 and zero diff/cmp results',
);

const stimulus = parseStimulus(stimulusPath);
assert.equal(stimulus.length, 277);
const expectedNormal = makeRows(stimulus, 'correct');
const expectedFault = makeRows(stimulus, 'early');
writeFileSync(join(resultDir, 'expected.csv'), serialize(expectedNormal));

const normal = parseActual(join(resultDir, 'normal.csv'));
const fault = parseActual(join(resultDir, 'fault.csv'));
const recovery = parseActual(join(resultDir, 'recovery.csv'));
compareRows(normal, expectedNormal, 'normal');
compareRows(fault, expectedFault, 'fault');
compareRows(recovery, expectedNormal, 'recovery');

const stateMismatchIds = expectedFault.filter((row) => !row.q_match).map((row) => row.id);
const highFlipMismatchIds = expectedFault.filter((row) => !row.high_flip_ok).map((row) => row.id);
const requiredStateIds = [
  6, 10, 13, 17, 20,
  ...Array.from({ length: 16 }, (_, index) => 36 + 16 * index),
];
const requiredHighFlipIds = [
  6, 7, 10, 13, 14, 17, 20,
  ...Array.from({ length: 16 }, (_, index) => [36 + 16 * index, 37 + 16 * index]).flat(),
];
assert.deepEqual(stateMismatchIds, requiredStateIds, 'fault state divergence set');
assert.deepEqual(highFlipMismatchIds, requiredHighFlipIds, 'fault high-bit flip divergence set');
assert.equal(stateMismatchIds.length, 21);
assert.equal(highFlipMismatchIds.length, 39);

function checkPeriod(rows, label, expectedStateErrors, expectedPhaseErrors) {
  const period = rows.filter((row) => row.id >= 22);
  assert.equal(period.length, 256, `${label}: enabled edge count`);
  assert.ok(period.every((row) => Number(row.en) === 1 && Number(row.load) === 0));
  assert.equal(period.at(-1).actual_after, '00', `${label}: period did not return to zero`);
  assert.equal(period.at(-1).expected_after, '00', `${label}: reference period did not return to zero`);
  assert.equal(period.filter((row) => row.high_flip_actual).length, 16,
    `${label}: high-bit flip count`);
  const lowWraps = period.filter((row) =>
    row.actual_before.endsWith('f') && row.actual_after.endsWith('0')).length;
  assert.equal(lowWraps, 16, `${label}: low-bit wrap count`);
  assert.equal(period.filter((row) => !row.q_match).length, expectedStateErrors,
    `${label}: period state mismatches`);
  assert.equal(period.filter((row) => !row.row_ok).length, expectedPhaseErrors,
    `${label}: period phase errors`);
}
checkPeriod(normal, 'normal', 0, 0);
checkPeriod(fault, 'fault', 16, 32);
checkPeriod(recovery, 'recovery', 0, 0);

const normalLog = readFileSync(join(resultDir, 'normal.log'), 'utf8');
const faultLog = readFileSync(join(resultDir, 'fault.log'), 'utf8');
const recoveryLog = readFileSync(join(resultDir, 'recovery.log'), 'utf8');
assert.match(normalLog, /TEST_PASS checks=277 errors=0 state_mismatches=0 high_flip_mismatches=0 period_errors=0/);
assert.match(faultLog, /TEST_FAIL checks=277 errors=39 state_mismatches=21 high_flip_mismatches=39 period_errors=32 period_state_mismatches=16/);
assert.match(recoveryLog, /TEST_PASS checks=277 errors=0 state_mismatches=0 high_flip_mismatches=0 period_errors=0/);
assert.equal(normalLog, recoveryLog, 'normal and recovery full logs differ');

console.log('EXPECTED_DIFF rows=277 differences=0 source=independent_node_model');
console.log(`FAULT_DIFF state_mismatches=21 high_flip_mismatches=39 failing_rows=39 state_ids=${stateMismatchIds.join(',')}`);
console.log('PERIOD_COMPARE normal="returned=1 high_flips=16 phase_errors=0" fault="returned=1 high_flips=16 phase_errors=32"');
console.log('RECOVERY_CMP csv=identical log=identical rows=277');
console.log('VERIFY_PASS raw_vvp=0/1/0 expected_diff=0 recovery_cmp=0 checks=277 fault_state_ids=21 fault_high_flip_rows=39');
