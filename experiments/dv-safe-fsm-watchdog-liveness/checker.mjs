#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';

function arg(name, fallback = null) {
  const i = process.argv.indexOf(`--${name}`);
  return i >= 0 ? process.argv[i + 1] : fallback;
}
const results = arg('results', 'results');
const rawExit = {
  normal: Number(arg('normal-rc', '-1')),
  fault: Number(arg('fault-rc', '-1')),
  recovery: Number(arg('recovery-rc', '-1')),
};
const fields = ['vector', 'step', 'injected', 'state', 'wait_count', 'start', 'ack', 'timeout', 'done', 'busy', 'event'];
const header = fields.join(',');
let failures = 0;
const fail = (message) => { failures += 1; console.error(`CHECK_FAIL ${message}`); };

function modelCase(name) {
  const rows = [];
  const add = (vector, step, injected, state, count, start, ack, timeout) => {
    const done = state === 3 ? 1 : 0;
    const busy = state === 1 ? 1 : 0;
    const event = timeout ? 'TIMEOUT' : done ? 'DONE' : state === 1 ? 'WAIT' : state === 2 ? 'RECOVER' : 'IDLE';
    rows.push([vector, step, injected, state, count, start, ack, timeout, done, busy, event].join(','));
  };
  const transaction = (vector, ackAt) => {
    add(vector, 0, 0, 1, 0, 1, 0, 0);
    let count = 0;
    const lastStep = name === 'fault' && vector === 3 ? 6 : 12;
    for (let step = 1; step <= lastStep; step += 1) {
      const ack = ackAt > 0 && step === ackAt ? 1 : 0;
      if (name === 'fault' && vector === 3) {
        add(vector, step, 0, 1, 0, 0, 0, 0);
        continue;
      }
      if (ack) {
        add(vector, step, 0, 3, 0, 0, 1, 0);
        add(vector, step + 1, 0, 0, 0, 0, 0, 0);
        return;
      }
      if (count >= 3) {
        add(vector, step, 0, 2, 0, 0, 0, 1);
        add(vector, step + 1, 0, 3, 0, 0, 0, 0);
        add(vector, step + 2, 0, 0, 0, 0, 0, 0);
        return;
      }
      count += 1;
      add(vector, step, 0, 1, count, 0, 0, 0);
    }
  };
  transaction(1, 1);
  transaction(2, 4);
  transaction(3, -1);
  if (name === 'fault') return `${[header, ...rows].join('\n')}\n`;
  transaction(4, 2);
  add(5, 0, 1, 2, 0, 0, 0, 1);
  add(5, 1, 0, 3, 0, 0, 0, 0);
  add(5, 2, 0, 0, 0, 0, 0, 0);
  transaction(6, 1);
  return `${[header, ...rows].join('\n')}\n`;
}

function read(file) {
  try { return fs.readFileSync(file, 'utf8'); }
  catch (error) { fail(`cannot_read ${file} ${error.message}`); return ''; }
}

function csvRows(text) {
  return text.trimEnd().split('\n').map((line) => line.split(','));
}

function compareFields(label, actualText, referenceText) {
  const a = csvRows(actualText);
  const b = csvRows(referenceText);
  let mismatches = 0;
  const max = Math.max(a.length, b.length);
  for (let line = 0; line < max; line += 1) {
    if (!a[line] || !b[line]) {
      mismatches += 1;
      if (mismatches <= 4) fail(`${label} missing_row line=${line + 1}`);
      continue;
    }
    for (let col = 0; col < fields.length; col += 1) {
      if (a[line][col] !== b[line][col]) {
        mismatches += 1;
        if (mismatches <= 8) {
          fail(`${label} line=${line + 1} vector=${b[line][0]} step=${b[line][1]} field=${fields[col]} expected=${b[line][col]} actual=${a[line][col]}`);
        }
      }
    }
  }
  return mismatches;
}

function makeDiff(leftName, rightName, leftText, rightText) {
  const left = leftText.trimEnd().split('\n');
  const right = rightText.trimEnd().split('\n');
  let first = 0;
  while (first < left.length && first < right.length && left[first] === right[first]) first += 1;
  const out = [`--- ${leftName}`, `+++ ${rightName}`];
  if (first === left.length && first === right.length) out.push('(no differences)');
  else {
    out.push(`@@ first_divergence_line=${first + 1} @@`);
    for (const line of left.slice(first)) out.push(`-${line}`);
    for (const line of right.slice(first)) out.push(`+${line}`);
  }
  return `${out.join('\n')}\n`;
}

const texts = {};
for (const name of ['normal', 'fault', 'recovery']) {
  texts[name] = read(path.join(results, `${name}.csv`));
  const expected = read(path.join('expected', `${name}.csv`));
  const model = modelCase(name);
  const modelMismatches = compareFields(`${name}_vs_model`, texts[name], model);
  const expectedMismatches = compareFields(`${name}_vs_expected`, texts[name], expected);
  console.log(`CSV case=${name} rows=${csvRows(texts[name]).length - 1} fields=${fields.length} model_mismatches=${modelMismatches} expected_mismatches=${expectedMismatches}`);
  const out = read(path.join(results, `${name}.out`));
  const expectedOut = read(path.join('expected', `${name}.out`));
  if (out !== expectedOut) fail(`${name}_raw_stdout_differs_from_expected`);
}

const normalLines = texts.normal.trimEnd().split('\n');
const faultLines = texts.fault.trimEnd().split('\n');
let first = 0;
while (first < normalLines.length && first < faultLines.length && normalLines[first] === faultLines[first]) first += 1;
let divergence = null;
if (first < normalLines.length && first < faultLines.length) {
  const a = normalLines[first].split(',');
  const b = faultLines[first].split(',');
  let col = a.findIndex((value, i) => value !== b[i]);
  if (col < 0) col = 0;
  divergence = { line: first + 1, vector: Number(a[0]), step: Number(a[1]), field: fields[col], normal: a[col], fault: b[col] };
}
console.log(`DIVERGENCE line=${divergence?.line} vector=${divergence?.vector} step=${divergence?.step} field=${divergence?.field} normal=${divergence?.normal} fault=${divergence?.fault}`);
if (divergence?.line !== 12 || divergence?.vector !== 3 || divergence?.step !== 1 || divergence?.field !== 'wait_count' || divergence?.normal !== '1' || divergence?.fault !== '0') {
  fail('fault_divergence_is_not_the_directed_counter_freeze');
}
if (texts.normal !== texts.recovery) fail('normal_and_recovery_csv_not_identical');
else console.log('RECOVERY_CMP normal_vs_recovery identical=true rows=26');

const faultDiff = makeDiff('results/normal.csv', 'results/fault.csv', texts.normal, texts.fault);
const recoveryDiff = makeDiff('results/normal.csv', 'results/recovery.csv', texts.normal, texts.recovery);
if (faultDiff !== read(path.join('expected', 'normal-vs-fault.diff'))) fail('normal_vs_fault_complete_diff_mismatch');
if (recoveryDiff !== read(path.join('expected', 'normal-vs-recovery.diff'))) fail('normal_vs_recovery_complete_diff_mismatch');

const summary = {
  raw_exit: rawExit,
  rows: { normal: csvRows(texts.normal).length - 1, fault: csvRows(texts.fault).length - 1, recovery: csvRows(texts.recovery).length - 1 },
  normal_vs_fault_first_divergence: divergence,
  normal_vs_recovery_identical: texts.normal === texts.recovery,
  normal: { vectors: 6, successes: 4, timeouts: 2 },
  fault: { completed_vectors: 2, failure: 'watchdog_counter_frozen' },
};
if (rawExit.normal !== 0 || rawExit.fault !== 1 || rawExit.recovery !== 0) {
  fail(`raw_exit_expected_0_1_0 actual_${rawExit.normal}_${rawExit.fault}_${rawExit.recovery}`);
}
const summaryText = `${JSON.stringify(summary, null, 2)}\n`;
if (summaryText !== read(path.join('expected', 'summary.json'))) fail('summary_json_mismatch');
console.log(`SUMMARY normal_rows=${summary.rows.normal} fault_rows=${summary.rows.fault} recovery_rows=${summary.rows.recovery} raw_exit=${rawExit.normal}/${rawExit.fault}/${rawExit.recovery} failures=${failures}`);
if (failures) {
  console.error(`RESULT FAIL checks_failed=${failures}`);
  process.exit(1);
}
console.log('RESULT PASS independent_model=3 csv_comparisons=6 complete_diffs=2 raw_exit=0/1/0');
