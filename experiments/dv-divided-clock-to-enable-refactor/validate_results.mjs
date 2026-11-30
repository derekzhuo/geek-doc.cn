import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { buildExpected, expectedCsv, SPEC } from './reference.mjs';

const dir = process.argv[2];
if (!dir) {
  console.error('usage: node validate_results.mjs <results-directory>');
  process.exit(2);
}

const header = [
  'cycle', 'time_ns', 'expected_pulse', 'expected_event', 'expected_seq',
  'div_pulse', 'div_event', 'div_seq', 'ce_pulse', 'ce_event', 'ce_seq',
  'div_match', 'ce_match',
];

function fail(message) {
  console.error(`VALIDATION_FAIL ${message}`);
  process.exit(1);
}

function parseCsv(name) {
  const text = readFileSync(join(dir, `${name}.csv`), 'utf8');
  const lines = text.trimEnd().split('\n');
  if (lines[0] !== header.join(',')) fail(`${name}: header mismatch`);
  if (lines.length !== SPEC.cycles + 1) fail(`${name}: row count ${lines.length - 1}`);
  return { text, rows: lines.slice(1).map((line) => {
    const values = line.split(',');
    if (values.length !== header.length) fail(`${name}: field count ${values.length}`);
    const row = {};
    header.forEach((field, index) => {
      if (!/^\d+$/.test(values[index])) fail(`${name}: ${field} is not an unsigned integer`);
      row[field] = Number(values[index]);
    });
    return row;
  }) };
}

function sameTransaction(row, prefix, expected) {
  return row[`${prefix}_pulse`] === expected.pulse &&
    row[`${prefix}_event`] === expected.event &&
    row[`${prefix}_seq`] === expected.seq;
}

const expected = buildExpected();
const wrongPhase = buildExpected(0);
const normal = parseCsv('normal');
const fault = parseCsv('fault');
const recovery = parseCsv('recovery');
let normalErrors = 0;
let faultDivErrors = 0;
let faultCeErrors = 0;
let recoveryErrors = 0;

for (let cycle = 0; cycle < SPEC.cycles; cycle += 1) {
  const exp = expected[cycle];
  const wrong = wrongPhase[cycle];
  for (const [name, csv] of [['normal', normal], ['fault', fault], ['recovery', recovery]]) {
    const row = csv.rows[cycle];
    const common = {
      cycle,
      time_ns: exp.time_ns,
      expected_pulse: exp.pulse,
      expected_event: exp.event,
      expected_seq: exp.seq,
    };
    for (const [field, value] of Object.entries(common)) {
      if (row[field] !== value) fail(`${name} cycle=${cycle} field=${field} actual=${row[field]} expected=${value}`);
    }
  }

  const n = normal.rows[cycle];
  const f = fault.rows[cycle];
  const r = recovery.rows[cycle];
  if (!sameTransaction(n, 'div', exp)) { normalErrors += 1; fail(`normal div cycle=${cycle}`); }
  if (!sameTransaction(n, 'ce', exp)) { normalErrors += 1; fail(`normal ce cycle=${cycle}`); }
  if (!sameTransaction(r, 'div', exp)) { recoveryErrors += 1; fail(`recovery div cycle=${cycle}`); }
  if (!sameTransaction(r, 'ce', exp)) { recoveryErrors += 1; fail(`recovery ce cycle=${cycle}`); }
  if (!sameTransaction(f, 'div', exp)) { faultDivErrors += 1; fail(`fault div cycle=${cycle}`); }
  if (!sameTransaction(f, 'ce', wrong)) fail(`fault ce does not match phase-zero prediction cycle=${cycle}`);

  if (n.div_match !== 1 || n.ce_match !== 1 || r.div_match !== 1 || r.ce_match !== 1) {
    fail(`normal/recovery match flag cycle=${cycle}`);
  }
  if (f.div_match !== 1) fail(`fault div_match cycle=${cycle}`);
  const expectedFaultMatch = sameTransaction(f, 'ce', exp) ? 1 : 0;
  if (f.ce_match !== expectedFaultMatch) fail(`fault ce_match cycle=${cycle}`);
  if (!expectedFaultMatch) faultCeErrors += 1;
}

if (normal.text !== recovery.text) fail('recovery CSV differs byte-for-byte from normal CSV');
if (normal.text === fault.text) fail('fault injection did not change the CSV');
if (faultCeErrors !== 12) fail(`fault CE mismatch count ${faultCeErrors}, expected 12`);

for (const [name, csv] of [['normal', normal], ['fault', fault], ['recovery', recovery]]) {
  for (const prefix of ['div', 'ce']) {
    const rows = csv.rows.map((row) => ({
      cycle: row.cycle,
      time_ns: row.time_ns,
      pulse: row[`${prefix}_pulse`],
      event: row[`${prefix}_event`],
      seq: row[`${prefix}_seq`],
    }));
    writeFileSync(join(dir, `${name}_${prefix}.actual.csv`), expectedCsv(rows));
  }
}

const expectedText = expectedCsv(expected);
if (readFileSync(join(dir, 'expected.csv'), 'utf8') !== expectedText) {
  fail('expected.csv differs from an independent regeneration from the specification');
}

console.log(`FIELD_CHECK rows=${SPEC.cycles} fields=${header.length} normal_errors=${normalErrors} fault_div_errors=${faultDivErrors} fault_ce_errors=${faultCeErrors} recovery_errors=${recoveryErrors}`);
console.log('FAULT_SIGNATURE ce_phase=0 expected_phase=1 mismatch_cycles=0,1,4,5,8,9,12,13,16,17,20,21');
console.log('VALIDATION_PASS expected_regenerated=yes fault_prediction=phase_zero recovery_byte_exact=yes');
