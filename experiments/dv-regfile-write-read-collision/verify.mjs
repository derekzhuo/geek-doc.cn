import fs from 'node:fs';
import assert from 'node:assert/strict';

const [mode, exitText, logPath, csvPath] = process.argv.slice(2);
assert.ok(['normal', 'fault', 'recovery'].includes(mode), 'unknown run mode');
const faulty = mode === 'fault';
assert.equal(Number(exitText), faulty ? 1 : 0, `${mode}: wrong raw vvp exit code`);

const schedule = [
  { id: 1, name: 'RESET_READ_R0', we: 0, wa: 0, wd: 0x00, ra: 0 },
  { id: 2, name: 'RESET_READ_R5', we: 0, wa: 0, wd: 0x00, ra: 5 },
  { id: 3, name: 'SAME_WRITE_R2', we: 1, wa: 2, wd: 0x55, ra: 2 },
  { id: 4, name: 'UNWRITTEN_READ_R6', we: 0, wa: 0, wd: 0x00, ra: 6 },
  { id: 5, name: 'DIFF_READ_R1', we: 1, wa: 2, wd: 0x66, ra: 1 },
  { id: 6, name: 'SAME_WRITE_R0', we: 1, wa: 0, wd: 0xc3, ra: 0 },
  { id: 7, name: 'RETAINED_READ_R2', we: 0, wa: 0, wd: 0x00, ra: 2 },
  { id: 8, name: 'OVERWRITE_R2', we: 1, wa: 2, wd: 0x77, ra: 2 },
  { id: 9, name: 'DIFF_READ_R2', we: 1, wa: 3, wd: 0xd4, ra: 2 },
  { id: 10, name: 'WRITE_DISABLED_R0', we: 0, wa: 0, wd: 0xee, ra: 0 },
  { id: 11, name: 'SAME_WRITE_R7', we: 1, wa: 7, wd: 0x5a, ra: 7 },
  { id: 12, name: 'UNWRITTEN_READ_R4', we: 0, wa: 0, wd: 0x00, ra: 4 }
];
const hex = value => value.toString(16).padStart(2, '0');
const model = Array.from({ length: 8 }, (_, i) => 0xa0 + i);
const expectedRows = [];
for (const vector of schedule) {
  const before = model[vector.wa];
  const after = vector.we ? vector.wd : before;
  const oldRead = model[vector.ra];
  const collision = vector.we && vector.wa === vector.ra;
  const collisionRead = collision ? vector.wd : oldRead;
  const common = { id: vector.id, name: vector.name, wa: vector.wa, wd: vector.wd, ra: vector.ra, before, after };
  const definitions = [
    ['TRANSPARENT', 'LIVE', collisionRead, collisionRead, 'TRANSPARENT_LIVE_DURING_WRITE'],
    ['WRITE_FIRST', 'EDGE', faulty && collision ? oldRead : collisionRead, collisionRead, 'WRITE_FIRST_NEW_IF_SAME'],
    ['READ_OLD', 'EDGE', oldRead, oldRead, 'READ_OLD_PRE_EDGE'],
    ['TRANSPARENT', 'EDGE', collisionRead, collisionRead, 'TRANSPARENT_LIVE_DURING_WRITE'],
    ['TRANSPARENT', 'STORED', collisionRead, collisionRead, 'TRANSPARENT_STORED_AFTER_WRITE']
  ];
  for (const [contract, phase, actual, expected, semantics] of definitions) {
    expectedRows.push({ ...common, contract, phase, actual, expected, semantics, verdict: actual === expected ? 'PASS' : 'FAIL' });
  }
  if (vector.we) model[vector.wa] = vector.wd;
}

const text = fs.readFileSync(logPath, 'utf8');
assert.ok(text.length > 0, 'empty simulation log');
const lines = text.trimEnd().split('\n');
assert.equal(lines[0], 'CONFIG depth=8 width=8 reset_base=a0 vectors=12 events_per_vector=5 clock_period_ns=10 live_offset_ns=2 edge_offset_ns=6');
const eventLines = lines.filter(line => line.startsWith('EVENT '));
assert.equal(eventLines.length, 60, 'wrong event row count');
const pattern = /^EVENT id=(\d+) name=(\S+) contract=(WRITE_FIRST|READ_OLD|TRANSPARENT) phase=(LIVE|EDGE|STORED) waddr=(\d+) wdata=([0-9a-f]{2}) raddr=(\d+) before=([0-9a-f]{2}) after=([0-9a-f]{2}) actual=([0-9a-f]{2}) expected=([0-9a-f]{2}) semantics=(\S+) verdict=(PASS|FAIL)$/;
const seen = new Set();
const actualRows = eventLines.map((line, index) => {
  const match = line.match(pattern);
  assert.ok(match, `malformed event line: ${line}`);
  const row = {
    id: Number(match[1]), name: match[2], contract: match[3], phase: match[4],
    wa: Number(match[5]), wd: parseInt(match[6], 16), ra: Number(match[7]),
    before: parseInt(match[8], 16), after: parseInt(match[9], 16),
    actual: parseInt(match[10], 16), expected: parseInt(match[11], 16),
    semantics: match[12], verdict: match[13]
  };
  assert.deepEqual(row, expectedRows[index], `unexpected event fields at row ${index + 1}`);
  const key = `${row.id}/${row.contract}/${row.phase}`;
  assert.ok(!seen.has(key), `duplicate event ${key}`);
  seen.add(key);
  return row;
});

const expectedMismatches = expectedRows.filter(row => row.verdict === 'FAIL').map(row =>
  `MISMATCH id=${row.id} name=${row.name} contract=${row.contract} phase=${row.phase} field=rdata expected=${hex(row.expected)} actual=${hex(row.actual)}`
);
assert.deepEqual(lines.filter(line => line.startsWith('MISMATCH ')), expectedMismatches, 'wrong failure vector list');
const errorCount = actualRows.filter(row => row.verdict === 'FAIL').length;
const failedVectorCount = new Set(actualRows.filter(row => row.verdict === 'FAIL').map(row => row.id)).size;
assert.equal(errorCount, faulty ? 4 : 0, 'wrong error count');
assert.equal(failedVectorCount, faulty ? 4 : 0, 'wrong failed vector count');
const summary = `${faulty ? 'TEST_FAIL' : 'TEST_PASS'} checks=60 errors=${errorCount} failed_vectors=${failedVectorCount} vectors=12 events=60 collisions=4`;
assert.ok(lines.includes(summary), `wrong or missing real summary: ${summary}`);

const csvLines = fs.readFileSync(csvPath, 'utf8').trimEnd().split('\n');
assert.equal(csvLines[0], 'id,name,contract,phase,waddr,wdata,raddr,before,after,actual,expected,semantics,verdict');
assert.equal(csvLines.length, 61, 'wrong CSV row count');
actualRows.forEach((row, index) => {
  const fields = [row.id, row.name, row.contract, row.phase, row.wa, hex(row.wd), row.ra,
    hex(row.before), hex(row.after), hex(row.actual), hex(row.expected), row.semantics, row.verdict].map(String);
  assert.deepEqual(csvLines[index + 1].split(','), fields, `CSV/log disagreement at row ${index + 1}`);
});
console.log(`CHECK_OK mode=${mode} raw_exit=${faulty ? 1 : 0} vectors=12 events=60 errors=${errorCount} failed_vectors=${failedVectorCount} csv_rows=60`);
