import fs from 'node:fs';
import assert from 'node:assert/strict';

const [mode, logPath, csvPath] = process.argv.slice(2);
assert.ok(['normal', 'fault', 'recovery'].includes(mode), 'unknown run mode');
const leads = [5000, 3000, 2000, 1500, 500];
const faulty = mode === 'fault';
const text = fs.readFileSync(logPath, 'utf8');
assert.ok(text.length > 0, 'empty simulation log');
const lines = text.trimEnd().split('\n');
assert.equal(lines[0], 'CONFIG release_window_ps=2000 clock_period_ps=10000 vectors=5 assertion_checks=3 beat_checks=12');
assert.equal(lines[1], 'STRUCT variant=direct class=DIRECT_ASYNC_RELEASE sync_stages=0 reset_endpoints=u_out.rst_n downstream=u_out.q');
assert.equal(lines[2], 'STRUCT variant=one class=ONE_STAGE_SYNC sync_stages=1 reset_endpoints=u_sync.rst_n,u_out.rst_n downstream=u_out.q');
assert.equal(lines[3], faulty
  ? 'STRUCT variant=two class=ONE_STAGE_SYNC sync_stages=1 reset_endpoints=u_sync.rst_n,u_out.rst_n downstream=u_out.q'
  : 'STRUCT variant=two class=TWO_STAGE_SYNC sync_stages=2 reset_endpoints=u_sync.rst_n,u_meta.rst_n,u_out.rst_n downstream=u_out.q');
const vectorLines = lines.filter(line => line.startsWith('VECTOR '));
assert.equal(vectorLines.length, 5, 'wrong vector count');
const seen = new Set();
const pattern = /^VECTOR id=(\d+) release_ps=(\d+) edge_ps=(\d+) lead_ps=(\d+) class=(SAFE|RELEASE_WINDOW) direct_stages=0 one_stages=1 two_stages=(\d+) direct_target=([01x]) one_target=([01x]) two_target=([01x]) direct_exit=(\d+) one_exit=(\d+) two_exit=(\d+) verdict=(PASS|FAIL)$/;

for (let index = 0; index < vectorLines.length; index++) {
  const match = vectorLines[index].match(pattern);
  assert.ok(match, `malformed vector line: ${vectorLines[index]}`);
  const [, id, release, edge, lead, className, twoStages, directTarget, oneTarget, twoTarget, directExit, oneExit, twoExit, verdict] = match;
  const n = index + 1;
  const windowHit = leads[index] < 2000;
  const expected = {
    release: 20000 + index * 50000 - leads[index],
    edge: 20000 + index * 50000,
    lead: leads[index],
    className: windowHit ? 'RELEASE_WINDOW' : 'SAFE',
    twoStages: faulty ? 1 : 2,
    directTarget: windowHit ? 'x' : '1',
    oneTarget: '0',
    twoTarget: '0',
    directExit: windowHit ? 1 : 0,
    oneExit: windowHit ? 2 : 1,
    twoExit: windowHit ? 3 : 2,
    verdict: faulty ? 'FAIL' : 'PASS'
  };
  assert.equal(Number(id), n, 'wrong vector order');
  assert.ok(!seen.has(id), `duplicate vector id ${id}`);
  seen.add(id);
  assert.deepEqual({
    release: Number(release), edge: Number(edge), lead: Number(lead), className,
    twoStages: Number(twoStages), directTarget, oneTarget, twoTarget,
    directExit: Number(directExit), oneExit: Number(oneExit), twoExit: Number(twoExit), verdict
  }, expected, `unexpected vector fields for ${n}`);
}

const mismatchLines = lines.filter(line => line.startsWith('MISMATCH '));
const expectedMismatches = faulty ? [
  ...[1, 2, 3].map(id => `MISMATCH id=${id} variant=two phase=beat_1 expected=0 actual=1`),
  ...[4, 5].flatMap(id => [
    `MISMATCH id=${id} variant=two phase=beat_1 expected=0 actual=x`,
    `MISMATCH id=${id} variant=two phase=beat_2 expected=x actual=1`
  ])
] : [];
assert.deepEqual(mismatchLines, expectedMismatches, 'wrong fault mismatch evidence');
const expectedSummary = faulty
  ? 'TEST_FAIL checks=75 errors=7 failed_vectors=5 vectors=5'
  : 'TEST_PASS checks=75 errors=0 failed_vectors=0 vectors=5';
assert.equal(lines.at(-1), expectedSummary, 'wrong summary');

const csvText = fs.readFileSync(csvPath, 'utf8');
assert.ok(csvText.length > 0, 'empty CSV');
const csvLines = csvText.trimEnd().split('\n');
assert.equal(csvLines[0], 'id,release_ps,edge_ps,lead_ps,class,direct_sync_stages,one_sync_stages,two_sync_stages,direct_target,one_target,two_target,direct_exit,one_exit,two_exit,verdict');
assert.equal(csvLines.length, 6, 'wrong CSV row count');
for (let index = 0; index < 5; index++) {
  const csvFields = csvLines[index + 1].split(',');
  const fields = vectorLines[index].match(pattern).slice(1);
  const expectedCsv = [fields[0], fields[1], fields[2], fields[3], fields[4], '0', '1', fields[5], fields[6], fields[7], fields[8], fields[9], fields[10], fields[11], fields[12]];
  assert.deepEqual(csvFields, expectedCsv, `CSV/log disagreement at vector ${index + 1}`);
}
console.log(`CHECK_OK mode=${mode} vectors=5 csv_rows=5 checks=75 summary=${expectedSummary}`);
