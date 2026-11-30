import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';

function fail(message) {
  throw new Error(message);
}

function requiredFile(root, name) {
  const file = path.join(root, name);
  if (!fs.existsSync(file)) fail(`missing required evidence: ${name}`);
  const text = fs.readFileSync(file, 'utf8');
  if (text.length === 0) fail(`empty required evidence: ${name}`);
  return text;
}

function csv(text, name, header) {
  const lines = text.trimEnd().split('\n');
  if (lines[0] !== header) fail(`bad CSV header: ${name}`);
  return lines.slice(1).map((line) => line.split(','));
}

function exactIds(rows, expected, label) {
  const ids = rows.map((row) => row[1]);
  if (new Set(ids).size !== ids.length) fail(`duplicate observation in ${label}`);
  if (JSON.stringify(ids) !== JSON.stringify(expected)) fail(`missing, reordered, or extra observation in ${label}`);
}

function fourStateResolution(a, b) {
  if (a === 'z' && b === 'z') return 'z';
  if (a === 'z') return b;
  if (b === 'z') return a;
  if (a === b) return a;
  return 'x';
}

function strongPullResolution(a, b) {
  return a === 'z' ? b : a;
}

function validate(root, runId) {
  if (!/^20\d{6}T\d{6}Z-\d+$/.test(runId)) fail('invalid current run identifier');
  const manifest = requiredFile(root, 'run_manifest.txt');
  if (!manifest.split('\n').includes(`RUN_ID=${runId}`)) fail('stale or mismatched run manifest');

  const normalLog = requiredFile(root, 'normal_sim.log');
  const faultLog = requiredFile(root, 'fault_sim.log');
  const recoveryLog = requiredFile(root, 'recovery_sim.log');
  const resolutionLog = requiredFile(root, 'resolution_sim.log');
  for (const [name, text] of Object.entries({ normal_sim: normalLog, fault_sim: faultLog, recovery_sim: recoveryLog, resolution_sim: resolutionLog })) {
    if (!text.includes(`EXIT[${name}]=0`)) fail(`missing zero simulator exit code: ${name}`);
  }

  const normalText = requiredFile(root, 'normal.csv');
  const recoveryText = requiredFile(root, 'recovery.csv');
  const normal = csv(normalText, 'normal.csv', 'run_id,id,a,b,y,functional_expected');
  const recovery = csv(recoveryText, 'recovery.csv', 'run_id,id,a,b,y,functional_expected');
  const functionalIds = ['V1', 'V2', 'V3', 'V4'];
  exactIds(normal, functionalIds, 'normal.csv');
  exactIds(recovery, functionalIds, 'recovery.csv');
  for (const [label, rows] of [['normal', normal], ['recovery', recovery]]) {
    for (const row of rows) {
      if (row[0] !== runId) fail(`stale run identifier in ${label}`);
      const expected = row[2] === row[3] ? '0' : '1';
      if (row[4] !== expected || row[5] !== expected) fail(`independent functional expectation failed in ${label}: ${row[1]}`);
    }
  }
  if (normalText !== recoveryText) fail('recovery CSV is not byte-identical to normal baseline');

  const fault = csv(requiredFile(root, 'fault.csv'), 'fault.csv', 'run_id,id,a,b,y,resolution_expected,functional_expected');
  exactIds(fault, ['F1', 'F2', 'F3', 'F4'], 'fault.csv');
  let observedConflicts = 0;
  for (const row of fault) {
    if (row[0] !== runId) fail('stale run identifier in fault.csv');
    const resolutionExpected = fourStateResolution(row[2], row[3]);
    const functionalExpected = row[2] === row[3] ? '0' : '1';
    if (row[5] !== resolutionExpected) fail(`incorrect fault resolution expectation: ${row[1]}`);
    if (row[6] !== functionalExpected) fail(`incorrect fault functional expectation: ${row[1]}`);
    if (row[4] !== resolutionExpected) fail(`fault observation disagrees with independent resolution: ${row[1]}`);
    if (row[4] === 'x') observedConflicts += 1;
  }
  if (observedConflicts !== 2) fail(`expected two observed X conflicts, found ${observedConflicts}`);

  const resolution = csv(requiredFile(root, 'resolution.csv'), 'resolution.csv', 'run_id,id,class,a,b,y,resolution_expected,strength_a,strength_b');
  const ids = [...Array.from({ length: 12 }, (_, i) => `R${String(i + 1).padStart(2, '0')}`), ...Array.from({ length: 5 }, (_, i) => `S${String(i + 1).padStart(2, '0')}`)];
  exactIds(resolution, ids, 'resolution.csv');
  for (const row of resolution) {
    if (row[0] !== runId) fail(`stale run identifier in resolution.csv: ${row[1]}`);
    const expected = row[2] === 'default' ? fourStateResolution(row[3], row[4]) : strongPullResolution(row[3], row[4]);
    if (row[6] !== expected) fail(`incorrect independently checked resolution expectation: ${row[1]}`);
    if (row[5] !== expected) fail(`observed resolution mismatch: ${row[1]}`);
    if (row[2] === 'default' && (row[7] !== 'strong' || row[8] !== 'strong')) fail(`wrong default strength labels: ${row[1]}`);
    if (row[2] === 'strength' && (row[7] !== 'strong' || row[8] !== 'pull')) fail(`wrong strength labels: ${row[1]}`);
  }

  const wireLint = requiredFile(root, 'fault_wire_lint.log');
  if (!/EXIT\[fault_wire_lint\]=0/.test(wireLint)) fail('legal wire lint exit evidence missing');
  const variableVerilatorLint = requiredFile(root, 'logic_variable_verilator.log');
  const driverLocations = variableVerilatorLint.match(/\.\.\. Location of offending driver/g) || [];
  if (!variableVerilatorLint.includes('%Warning-MULTIDRIVEN') || driverLocations.length !== 2) fail('Verilator must identify both variable driver source locations');
  if (!variableVerilatorLint.includes('logic_variable_bad.sv:6:12') || !variableVerilatorLint.includes('logic_variable_bad.sv:7:12')) fail('Verilator driver line numbers missing');
  if (!/EXIT\[logic_variable_verilator\]=[1-9]\d*/.test(variableVerilatorLint)) fail('Verilator variable lint nonzero exit code missing');
  const variableLint = requiredFile(root, 'logic_variable_iverilog.log');
  if (!/multiple drivers/i.test(variableLint) || !/EXIT\[logic_variable_iverilog\]=[1-9]\d*/.test(variableLint)) fail('logic variable rejection evidence missing');

  const twoState = requiredFile(root, 'verilator_twostate_run.log');
  const twoStateRows = [...twoState.matchAll(/TWOSTATE_OBS a=([01]) b=([01]) y=([01])/g)];
  if (twoStateRows.length !== 4) fail('two-state observation set is incomplete');
  if (!/EXIT\[verilator_twostate_run\]=0/.test(twoState)) fail('two-state run exit code missing');

  return { normal: normal.length, fault: fault.length, recovery: recovery.length, resolution: resolution.length, conflicts: observedConflicts, twoState: twoStateRows.length };
}

function selfTest(root, runId) {
  const source = path.resolve(root);
  const cases = {
    'missing-log': (dir) => fs.unlinkSync(path.join(dir, 'recovery_sim.log')),
    'empty-log': (dir) => fs.writeFileSync(path.join(dir, 'normal_sim.log'), ''),
    'forged-count': (dir) => {
      const file = path.join(dir, 'fault.csv');
      const header = fs.readFileSync(file, 'utf8').split('\n')[0];
      fs.writeFileSync(file, `${header}\n`);
      fs.appendFileSync(path.join(dir, 'fault_sim.log'), 'FAULT_SUMMARY vectors=4 resolution_errors=0 conflicts=2\n');
    },
    'stale-id': (dir) => {
      const file = path.join(dir, 'resolution.csv');
      fs.writeFileSync(file, fs.readFileSync(file, 'utf8').replaceAll(runId, '20000101T000000Z-1'));
    },
    'deleted-observation': (dir) => {
      const file = path.join(dir, 'resolution.csv');
      fs.writeFileSync(file, fs.readFileSync(file, 'utf8').split('\n').filter((line) => !line.includes(',R07,')).join('\n'));
    },
    'wrong-resolution-expectation': (dir) => {
      const file = path.join(dir, 'fault.csv');
      const lines = fs.readFileSync(file, 'utf8').trimEnd().split('\n');
      const row = lines[2].split(',');
      row[5] = '0';
      lines[2] = row.join(',');
      fs.writeFileSync(file, `${lines.join('\n')}\n`);
    },
  };
  for (const [name, mutate] of Object.entries(cases)) {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), `multidriver-${name}-`));
    try {
      fs.cpSync(source, dir, { recursive: true });
      mutate(dir);
      let rejected = false;
      try {
        validate(dir, runId);
      } catch {
        rejected = true;
      }
      if (!rejected) fail(`negative control bypassed validator: ${name}`);
      console.log(`NEGATIVE_REJECT name=${name}`);
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  }
}

const args = process.argv.slice(2);
if (args[0] === '--self-test') {
  selfTest(args[1], args[2]);
  console.log('NEGATIVE_CONTROLS_PASS cases=6');
} else {
  const result = validate(args[0], args[1]);
  console.log(`INDEPENDENT_CHECK_PASS normal=${result.normal} fault=${result.fault} recovery=${result.recovery} resolution=${result.resolution} conflicts=${result.conflicts} twostate=${result.twoState}`);
}
