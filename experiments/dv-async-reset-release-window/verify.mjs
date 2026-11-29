import fs from 'node:fs';
import assert from 'node:assert/strict';

const [mode, logPath, csvPath] = process.argv.slice(2);
assert.ok(['normal', 'fault', 'recovery'].includes(mode), 'unknown run mode');
const leads = [5000, 3500, 3000, 2500, 2000, 1500, 500];
const classes = ['BOTH_SAFE', 'BOTH_SAFE', 'B_BOUNDARY', 'B_LATE', 'A_BOUNDARY_B_LATE', 'BOTH_LATE', 'BOTH_LATE'];
const faulty = mode === 'fault';
const text = fs.readFileSync(logPath, 'utf8');
assert.ok(text.length > 0, 'empty simulation log');
const lines = text.trimEnd().split('\n');
assert.equal(lines[0], 'CONFIG window_a_ps=2000 offset_a_ps=0 window_b_ps=2500 offset_b_ps=500 vectors=7');
const vectorLines = lines.filter(line => line.startsWith('VECTOR '));
assert.equal(vectorLines.length, 7, 'wrong vector count');
const seen = new Set();
const pattern = /^VECTOR id=(\d+) release_ps=(\d+) edge_ps=(\d+) lead_ps=(\d+) class=(\S+) exp_a=([01x]) q_a=([01x]) exp_b=([01x]) q_b=([01x]) exit_a=(\d+) exit_b=(\d+) delta=(\d+) verdict=(PASS|FAIL)$/;

for (let index = 0; index < vectorLines.length; index++) {
  const match = vectorLines[index].match(pattern);
  assert.ok(match, `malformed vector line: ${vectorLines[index]}`);
  const [, id, release, edge, lead, className, expA, actualA, expB, actualB, exitA, exitB, delta, verdict] = match;
  const n = index + 1;
  const expectedA = leads[index] >= 2000 ? '1' : 'x';
  const expectedB = leads[index] >= 3000 ? '1' : 'x';
  const shouldFail = faulty && n >= 4;
  assert.equal(Number(id), n, 'wrong vector order');
  assert.ok(!seen.has(id), `duplicate vector id ${id}`);
  seen.add(id);
  assert.deepEqual(
    { release: Number(release), edge: Number(edge), lead: Number(lead), className, expA, expB, exitA: Number(exitA), exitB: Number(exitB), delta: Number(delta), verdict },
    { release: 20000 + index * 30000 - leads[index], edge: 20000 + index * 30000, lead: leads[index], className: classes[index], expA: expectedA, expB: expectedB, exitA: expectedA === 'x' ? 1 : 0, exitB: expectedB === 'x' ? 1 : 0, delta: (expectedB === 'x' ? 1 : 0) - (expectedA === 'x' ? 1 : 0), verdict: shouldFail ? 'FAIL' : 'PASS' },
    `unexpected planned fields for vector ${n}`
  );
  assert.equal(actualA, shouldFail && expectedA === 'x' ? '1' : expectedA, `wrong q_a for vector ${n}`);
  assert.equal(actualB, shouldFail && expectedB === 'x' ? '1' : expectedB, `wrong q_b for vector ${n}`);
}
assert.equal(lines.filter(line => line.startsWith('MISMATCH ')).length, faulty ? 6 : 0, 'wrong mismatch count');
const expectedSummary = faulty
  ? 'TEST_FAIL checks=28 errors=6 failed_vectors=4 vectors=7'
  : 'TEST_PASS checks=28 errors=0 failed_vectors=0 vectors=7';
assert.equal(lines.at(-1), expectedSummary, 'wrong summary');

const csvText = fs.readFileSync(csvPath, 'utf8');
assert.ok(csvText.length > 0, 'empty CSV');
const csvLines = csvText.trimEnd().split('\n');
assert.equal(csvLines[0], 'id,release_ps,edge_ps,lead_ps,class,expected_a,q_a,expected_b,q_b,exit_a,exit_b,delta_cycles,verdict');
assert.equal(csvLines.length, 8, 'wrong CSV row count');
for (let index = 0; index < 7; index++) {
  const csvFields = csvLines[index + 1].split(',');
  const logFields = vectorLines[index].match(pattern).slice(1);
  const expectedCsv = [logFields[0], logFields[1], logFields[2], logFields[3], logFields[4], logFields[5], logFields[6], logFields[7], logFields[8], logFields[9], logFields[10], logFields[11], logFields[12]];
  assert.deepEqual(csvFields, expectedCsv, `CSV/log disagreement at vector ${index + 1}`);
}
console.log(`CHECK_OK mode=${mode} vectors=7 csv_rows=7 summary=${expectedSummary}`);
