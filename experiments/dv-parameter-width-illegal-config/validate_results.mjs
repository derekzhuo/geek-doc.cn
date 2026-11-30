import fs from 'node:fs';
import path from 'node:path';

const root = process.argv[2] || 'results';
const cases = JSON.parse(fs.readFileSync(new URL('./cases.json', import.meta.url), 'utf8'));
const statusPath = path.join(root, 'status.tsv');
const rows = fs.readFileSync(statusPath, 'utf8').trim().split('\n').slice(1).map(line => {
  const [name, compile_rc, sim_rc] = line.split('\t');
  return {name, compile_rc: Number(compile_rc), sim_rc: sim_rc === 'NA' ? null : Number(sim_rc)};
});
const failures = [];
const byName = new Map(rows.map(row => [row.name, row]));
if (rows.length !== cases.length || byName.size !== cases.length)
  failures.push(`status rows=${rows.length} unique=${byName.size} expected=${cases.length}`);

for (const test of cases) {
  const row = byName.get(test.name);
  if (!row) { failures.push(`${test.name}: missing status`); continue; }
  const compileLog = fs.readFileSync(path.join(root, `${test.name}.compile.log`), 'utf8');
  const simPath = path.join(root, `${test.name}.sim.log`);
  const simLog = fs.existsSync(simPath) ? fs.readFileSync(simPath, 'utf8') : '';
  if (test.valid) {
    if (row.compile_rc !== 0) failures.push(`${test.name}: valid compile rc=${row.compile_rc}`);
    if (row.sim_rc !== 0) failures.push(`${test.name}: valid sim rc=${row.sim_rc}`);
    const expected = `FUNCTION_PASS W=${test.W} DEPTH=${test.DEPTH} ADDR_W=${test.ADDR_W} vectors=${2 * test.DEPTH} errors=0`;
    if (!simLog.includes(expected)) failures.push(`${test.name}: missing exact functional summary`);
    if (simLog.includes('FUNCTION_MISMATCH') || simLog.includes('CONFIG_REJECT'))
      failures.push(`${test.name}: valid run contains rejection or mismatch`);
  } else if (row.compile_rc !== 0) {
    if (row.sim_rc !== null) failures.push(`${test.name}: simulation ran after compile rejection`);
    if (!/(error:|sorry:|syntax error)/i.test(compileLog))
      failures.push(`${test.name}: nonzero compile lacks tool diagnostic`);
    console.log(`CHECK_PASS case=${test.name} source=TOOL_COMPILE compile_rc=${row.compile_rc}`);
  } else {
    if (row.sim_rc === null || row.sim_rc === 0)
      failures.push(`${test.name}: invalid simulation was not rejected rc=${row.sim_rc}`);
    if (!simLog.includes(`CONFIG_REJECT reason=${test.reason} `))
      failures.push(`${test.name}: missing exact ${test.reason} self-check marker`);
    if (!simLog.includes('FATAL:')) failures.push(`${test.name}: self-check lacks fatal termination`);
    console.log(`CHECK_PASS case=${test.name} source=SELF_INITIAL compile_rc=0 sim_rc=${row.sim_rc}`);
  }
  if (test.valid)
    console.log(`CHECK_PASS case=${test.name} source=FUNCTION compile_rc=0 sim_rc=0`);
}

if (failures.length) {
  for (const failure of failures) console.error(`CHECK_FAIL ${failure}`);
  process.exit(1);
}
console.log(`INDEPENDENT_CHECK_PASS cases=${cases.length} valid=${cases.filter(c => c.valid).length} rejected=${cases.filter(c => !c.valid).length}`);
