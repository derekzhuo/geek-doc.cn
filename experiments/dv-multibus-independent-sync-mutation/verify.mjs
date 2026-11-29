import fs from 'node:fs';
import assert from 'node:assert/strict';

const [mode, exitText, logPath, csvPath] = process.argv.slice(2);
assert.ok(['normal', 'fault', 'recovery'].includes(mode), 'unknown run mode');
const faulty = mode === 'fault';
const expectedExit = faulty ? 1 : 0;
assert.equal(Number(exitText), expectedExit, `${mode}: wrong raw vvp exit code`);

const vectors = [
  { id: 1, name: 'ALL_BEFORE', phases: [-2000, -2000, -2000, -2000], source: ['4', '4', '4'], sync1: ['4', '4', '4'], sync2: ['3', '4', '4'], classes: ['LEGAL_OLD', 'LEGAL_NEW', 'LEGAL_NEW'] },
  { id: 2, name: 'SKEW_TO_7', phases: [-3500, -500, 500, 3500], source: ['5', '4', '4'], sync1: ['7', '4', '4'], sync2: ['3', '7', '4'], classes: ['LEGAL_OLD', 'ILLEGAL_MIX', 'LEGAL_NEW'] },
  { id: 3, name: 'SKEW_TO_0', phases: [3500, 500, -500, -3500], source: ['4', '4', '4'], sync1: ['0', '4', '4'], sync2: ['3', '0', '4'], classes: ['LEGAL_OLD', 'ILLEGAL_MIX', 'LEGAL_NEW'] },
  { id: 4, name: 'SKEW_TO_6', phases: [3500, -500, 500, -3500], source: ['4', '4', '4'], sync1: ['6', '4', '4'], sync2: ['3', '6', '4'], classes: ['LEGAL_OLD', 'ILLEGAL_MIX', 'LEGAL_NEW'] }
];
const text = fs.readFileSync(logPath, 'utf8');
assert.ok(text.length > 0, 'empty simulation log');
const lines = text.trimEnd().split('\n');
assert.equal(lines[0], 'CONFIG old=3 new=4 bits=4 stages=2 sample_delay_ps=1000 vectors=4 cycles_per_vector=3');
const cycleLines = lines.filter(line => line.startsWith('CYCLE '));
assert.equal(cycleLines.length, 12, 'wrong cycle row count');
const pattern = /^CYCLE id=(\d+) name=(\S+) rel=(\d+) phases=(-?\d+):(-?\d+):(-?\d+):(-?\d+) source=([0-9a-f]) sync1=([0-9a-f]) sync2=([0-9a-f]) sampled=([0-9a-f]) class=(LEGAL_OLD|LEGAL_NEW|ILLEGAL_MIX) accept=([01]) verdict=(PASS|FAIL)$/;
const seen = new Set();

for (const vector of vectors) {
  for (let rel = 0; rel < 3; rel++) {
    const index = (vector.id - 1) * 3 + rel;
    const match = cycleLines[index].match(pattern);
    assert.ok(match, `malformed cycle line: ${cycleLines[index]}`);
    const actual = {
      id: Number(match[1]), name: match[2], rel: Number(match[3]),
      phases: [Number(match[4]), Number(match[5]), Number(match[6]), Number(match[7])],
      source: match[8], sync1: match[9], sync2: match[10], sampled: match[11],
      className: match[12], accept: match[13], verdict: match[14]
    };
    const illegal = vector.classes[rel] === 'ILLEGAL_MIX';
    const expected = {
      id: vector.id, name: vector.name, rel, phases: vector.phases,
      source: vector.source[rel], sync1: vector.sync1[rel], sync2: vector.sync2[rel], sampled: vector.sync2[rel],
      className: vector.classes[rel], accept: faulty ? '1' : (illegal ? '0' : '1'),
      verdict: faulty && illegal ? 'FAIL' : 'PASS'
    };
    assert.deepEqual(actual, expected, `unexpected fields for vector ${vector.id} rel ${rel}`);
    const key = `${actual.id}/${actual.rel}`;
    assert.ok(!seen.has(key), `duplicate cycle ${key}`);
    seen.add(key);
  }
}

const mismatchLines = lines.filter(line => line.startsWith('MISMATCH '));
assert.equal(mismatchLines.length, faulty ? 3 : 0, 'wrong mismatch count');
if (faulty) {
  assert.deepEqual(mismatchLines, [
    'MISMATCH id=2 rel=1 field=accept expected=0 actual=1',
    'MISMATCH id=3 rel=1 field=accept expected=0 actual=1',
    'MISMATCH id=4 rel=1 field=accept expected=0 actual=1'
  ]);
}
const expectedSummary = faulty
  ? 'TEST_FAIL checks=60 errors=3 failed_vectors=3 vectors=4 cycles=12 illegal_observed=3 illegal_rejected=0'
  : 'TEST_PASS checks=60 errors=0 failed_vectors=0 vectors=4 cycles=12 illegal_observed=3 illegal_rejected=3';
assert.equal(lines.at(-1), expectedSummary, 'wrong summary');

const csvLines = fs.readFileSync(csvPath, 'utf8').trimEnd().split('\n');
assert.equal(csvLines[0], 'id,name,rel,phases,source,sync1,sync2,sampled,class,accept,verdict');
assert.equal(csvLines.length, 13, 'wrong CSV row count');
for (let index = 0; index < cycleLines.length; index++) {
  const m = cycleLines[index].match(pattern);
  const expectedCsv = [m[1], m[2], m[3], `${m[4]}:${m[5]}:${m[6]}:${m[7]}`, m[8], m[9], m[10], m[11], m[12], m[13], m[14]];
  assert.deepEqual(csvLines[index + 1].split(','), expectedCsv, `CSV/log disagreement at row ${index + 1}`);
}
console.log(`CHECK_OK mode=${mode} raw_exit=${expectedExit} vectors=4 cycles=12 csv_rows=12 summary=${expectedSummary}`);
