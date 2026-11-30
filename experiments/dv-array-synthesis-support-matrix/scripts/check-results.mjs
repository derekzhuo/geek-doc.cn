#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';

const arrays = ['fixed_unpacked', 'packed', 'dynamic'];
const tops = {
  fixed_unpacked: 'fixed_unpacked_array',
  packed: 'packed_array',
  dynamic: 'dynamic_array'
};
const normalSims = [
  ...arrays.flatMap((name) => [`vvp_${name}`, `verilator_run_${name}`]),
  'vvp_recovery'
];
const expectedRc = {
  version_iverilog: 0,
  version_yosys: 0,
  version_verilator: 0,
  iverilog_fault: 0,
  vvp_fault: 1,
  iverilog_recovery: 0,
  vvp_recovery: 0
};
for (const name of arrays) {
  expectedRc[`iverilog_${name}`] = 0;
  expectedRc[`vvp_${name}`] = 0;
  expectedRc[`verilator_${name}`] = 0;
  expectedRc[`verilator_run_${name}`] = 0;
  expectedRc[`yosys_${name}`] = name === 'dynamic' ? 1 : 0;
}
const expectedPattern = ['a5', '99', 'dd', '11'];

function invariant(condition, message) {
  if (!condition) throw new Error(message);
}

function blocksOf(text) {
  const blocks = new Map();
  let current = null;
  for (const line of text.split(/\r?\n/)) {
    const command = line.match(/^COMMAND id=([a-z0-9_]+) argv=(.+)$/);
    if (command) {
      invariant(!blocks.has(command[1]), `duplicate command block: ${command[1]}`);
      current = { command: command[2], lines: [line], raw: null };
      blocks.set(command[1], current);
      continue;
    }
    if (!current) continue;
    current.lines.push(line);
    const raw = line.match(/^RAW id=([a-z0-9_]+) exit=(-?\d+)$/);
    if (raw) {
      invariant(raw[1] === [...blocks.keys()].at(-1), `RAW id mismatch: ${line}`);
      current.raw = Number(raw[2]);
    }
  }
  return blocks;
}

function checkSimulation(block, id, shouldFail) {
  const lines = block.lines.join('\n');
  const expectedArray = id === 'vvp_recovery' || id === 'vvp_fault'
    ? 'fixed_unpacked'
    : id.replace(/^vvp_|^verilator_run_/, '');
  const checks = [...lines.matchAll(/^CHECK array=([a-z_]+) step=(\d+) expected=([0-9a-f]{2}) actual=([0-9a-f]{2}) (PASS|FAIL)$/gm)];
  invariant(checks.length === 4, `${id}: expected four CHECK records, got ${checks.length}`);
  const seen = new Set();
  let passed = 0;
  let failed = 0;
  for (const match of checks) {
    const [, array, stepText, expected, actual, status] = match;
    const step = Number(stepText);
    invariant(step >= 0 && step < 4 && !seen.has(step), `${id}: duplicate or illegal step ${step}`);
    seen.add(step);
    invariant(array === expectedArray, `${id}: expected array ${expectedArray}, got ${array}`);
    invariant(expected === expectedPattern[step], `${id}: wrong independent expected value at step ${step}`);
    const computedStatus = expected === actual ? 'PASS' : 'FAIL';
    invariant(status === computedStatus, `${id}: status does not match expected/actual at step ${step}`);
    if (status === 'PASS') passed++; else failed++;
  }
  const summary = lines.match(/^SUMMARY array=([a-z_]+) checks=(\d+) passed=(\d+) failed=(\d+)$/m);
  invariant(summary, `${id}: missing summary`);
  invariant(summary[1] === expectedArray, `${id}: summary array identity mismatch`);
  invariant(Number(summary[2]) === 4, `${id}: wrong summary check count`);
  invariant(Number(summary[3]) === passed && Number(summary[4]) === failed,
    `${id}: summary counts disagree with recomputed ${passed}/${failed}`);
  if (shouldFail) {
    invariant(passed === 0 && failed === 4, `${id}: injected fault must fail all four reads`);
    invariant(/injected read fault detected/.test(lines), `${id}: missing injected-fault diagnostic`);
  } else {
    invariant(passed === 4 && failed === 0, `${id}: normal simulation has failures`);
    invariant(new RegExp(`^RESULT array=${summary[1]} PASS$`, 'm').test(lines), `${id}: missing PASS result`);
  }
  return { passed, failed };
}

function cellCounts(root, array, stage) {
  const file = path.join(root, 'build', `${tops[array]}_${stage}.json`);
  const json = JSON.parse(fs.readFileSync(file, 'utf8'));
  const module = json.modules[tops[array]];
  invariant(module, `${array}: missing ${stage} JSON module`);
  const counts = {};
  for (const cell of Object.values(module.cells)) counts[cell.type] = (counts[cell.type] || 0) + 1;
  return counts;
}

function parseYosysStatistics(text, array, source) {
  const totals = [...text.matchAll(/^[ \t]+Number of cells:[ \t]+(\d+)$/gm)].map((match) => Number(match[1]));
  invariant(totals.length === 3, `${array}: ${source} expected generic and two mapped statistics`);
  const counts = {};
  for (const match of text.matchAll(/^[ \t]+(\$[^\s]+)[ \t]+(\d+)$/gm)) {
    counts[match[1]] = (counts[match[1]] || 0) + Number(match[2]);
  }
  return { totals, counts };
}

function checkYosysStatistics(root, array, generic, mapped, aggregate) {
  const raw = fs.readFileSync(path.join(root, 'results', 'tools', `yosys_${array}.log`), 'utf8');
  const genericTotal = Object.values(generic).reduce((a, b) => a + b, 0);
  const mappedTotal = Object.values(mapped).reduce((a, b) => a + b, 0);
  const expected = {};
  for (const counts of [generic, mapped, mapped]) {
    for (const [type, count] of Object.entries(counts)) expected[type] = (expected[type] || 0) + count;
  }
  const canonical = (counts) => JSON.stringify(Object.entries(counts).sort(([a], [b]) => a.localeCompare(b)));
  const parsed = [
    parseYosysStatistics(raw, array, 'raw log'),
    parseYosysStatistics(aggregate, array, 'aggregate log')
  ];
  for (const { totals, counts } of parsed) {
    invariant(totals[0] === genericTotal && totals[1] === mappedTotal && totals[2] === mappedTotal,
      `${array}: Yosys log totals disagree with JSON`);
    invariant(canonical(counts) === canonical(expected), `${array}: Yosys cell types disagree with JSON`);
  }
  invariant(canonical(parsed[0].counts) === canonical(parsed[1].counts),
    `${array}: aggregate and raw Yosys statistics differ`);
}

function validate(text, root, artifacts = true) {
  invariant(typeof text === 'string' && text.trim().length > 0, 'empty aggregate log');
  invariant(text.split(/\r?\n/).length >= 100, 'aggregate log is too short to contain the run');
  const blocks = blocksOf(text);
  for (const [id, rc] of Object.entries(expectedRc)) {
    invariant(blocks.has(id), `missing command block: ${id}`);
    invariant(blocks.get(id).raw === rc, `${id}: expected raw exit ${rc}, got ${blocks.get(id).raw}`);
    invariant(blocks.get(id).command.length > 0, `${id}: empty command`);
  }
  invariant(blocks.size === Object.keys(expectedRc).length, 'unexpected extra command blocks');
  invariant(/TOOL iverilog version=Icarus Verilog version 13\.0 \(stable\)/.test(text), 'missing pinned Icarus version');
  invariant(/TOOL yosys version=Yosys 0\.47 /.test(text), 'missing pinned Yosys version');
  invariant(/TOOL verilator version=Verilator 5\.054 2026-11-01/.test(text), 'missing pinned Verilator version');

  const dynamicText = blocks.get('yosys_dynamic').lines.join('\n');
  invariant(/src\/dynamic_array\.sv:8: ERROR: syntax error, unexpected '\]'/.test(dynamicText),
    'dynamic-array Yosys diagnostic was removed or changed');

  for (const id of normalSims) checkSimulation(blocks.get(id), id, false);
  checkSimulation(blocks.get('vvp_fault'), 'vvp_fault', true);

  if (artifacts) {
    for (const id of Object.keys(expectedRc)) {
      const rawFile = path.join(root, 'results', 'tools', `${id}.log`);
      invariant(fs.existsSync(rawFile), `${id}: missing raw tool log`);
      const raw = fs.readFileSync(rawFile, 'utf8');
      invariant(raw.trim().length > 0, `${id}: empty raw tool log`);
      invariant(new RegExp(`^RAW id=${id} exit=${expectedRc[id]}$`, 'm').test(raw), `${id}: raw log exit mismatch`);
      invariant(raw.includes(blocks.get(id).command), `${id}: raw log command mismatch`);
      if (normalSims.includes(id) || id === 'vvp_fault') {
        const rawBlocks = blocksOf(raw);
        invariant(rawBlocks.size === 1 && rawBlocks.has(id), `${id}: raw simulation command identity mismatch`);
        const semanticEvidence = (block) => block.lines
          .filter((line) => /^(CHECK array=|SUMMARY array=|RESULT array=|FATAL:)/.test(line)).join('\n');
        invariant(semanticEvidence(rawBlocks.get(id)) === semanticEvidence(blocks.get(id)),
          `${id}: aggregate and raw simulation evidence differ`);
        checkSimulation(rawBlocks.get(id), id, id === 'vvp_fault');
      }
    }
    const dynamicRaw = fs.readFileSync(path.join(root, 'results', 'tools', 'yosys_dynamic.log'), 'utf8');
    invariant(/ERROR: syntax error, unexpected '\]'/.test(dynamicRaw), 'raw dynamic-array diagnostic missing');
  }

  const resources = {};
  if (artifacts) {
    for (const array of ['fixed_unpacked', 'packed']) {
      const generic = cellCounts(root, array, 'generic');
      const mapped = cellCounts(root, array, 'mapped');
      const genericTotal = Object.values(generic).reduce((a, b) => a + b, 0);
      const mappedTotal = Object.values(mapped).reduce((a, b) => a + b, 0);
      resources[array] = { generic, mapped, genericTotal, mappedTotal };
    }
    invariant(resources.fixed_unpacked.generic.$mem_v2 === 1, 'fixed unpacked array did not map to one generic memory');
    invariant(resources.fixed_unpacked.genericTotal === 4, 'fixed unpacked generic cell count changed');
    invariant(resources.fixed_unpacked.mappedTotal === 64, 'fixed unpacked mapped cell count changed');
    invariant(resources.packed.generic.$dffe === 1, 'packed array did not remain a vector register before memory mapping');
    invariant(!resources.packed.generic.$mem_v2, 'packed array unexpectedly became a generic memory');
    invariant(resources.packed.genericTotal === 8, 'packed generic cell count changed');
    invariant(resources.packed.mappedTotal === 239, 'packed mapped cell count changed');
    for (const array of ['fixed_unpacked', 'packed']) {
      checkYosysStatistics(root, array, resources[array].generic, resources[array].mapped,
        blocks.get(`yosys_${array}`).lines.join('\n'));
    }
  }
  return resources;
}

function writeMatrix(file, resources) {
  const rows = [
    'array\ttool\tversion\tcompile_or_elaborate\tfunctional_simulation\tsynthesis\tgeneric_mapping\tmapped_cells',
    'fixed_unpacked\tIcarus Verilog\t13.0 stable\tPASS\t4/4 PASS\tnot_run\t-\t-',
    'packed\tIcarus Verilog\t13.0 stable\tPASS\t4/4 PASS\tnot_run\t-\t-',
    'dynamic\tIcarus Verilog\t13.0 stable\tPASS\t4/4 PASS\tnot_run\t-\t-',
    'fixed_unpacked\tVerilator\t5.054\tPASS\t4/4 PASS\tnot_run\t-\t-',
    'packed\tVerilator\t5.054\tPASS\t4/4 PASS\tnot_run\t-\t-',
    'dynamic\tVerilator\t5.054\tPASS\t4/4 PASS\tnot_run\t-\t-',
    `fixed_unpacked\tYosys\t0.47\tPASS\tnot_run\tPASS\tmem_v2=1 cells=${resources.fixed_unpacked.genericTotal}\t${resources.fixed_unpacked.mappedTotal}`,
    `packed\tYosys\t0.47\tPASS\tnot_run\tPASS\tdffe=1 cells=${resources.packed.genericTotal}\t${resources.packed.mappedTotal}`,
    'dynamic\tYosys\t0.47\tFAIL parse\tnot_run\tFAIL parse\tdynamic declaration rejected\t-'
  ];
  fs.writeFileSync(file, `${rows.join('\n')}\n`);
}

function selfTest(text, root) {
  const cases = [
    ['empty-log', () => ''],
    ['self-reported-counts-without-checks', (s) => s.replace(/^CHECK .*$/gm, '')],
    ['wrong-pass-count', (s) => s.replace('SUMMARY array=fixed_unpacked checks=4 passed=4 failed=0', 'SUMMARY array=fixed_unpacked checks=4 passed=3 failed=0')],
    ['promote-dynamic-synthesis-failure', (s) => s.replace('RAW id=yosys_dynamic exit=1', 'RAW id=yosys_dynamic exit=0')],
    ['delete-dynamic-diagnostic', (s) => s.replace("src/dynamic_array.sv:8: ERROR: syntax error, unexpected ']'", '')],
    ['flip-injected-failure-to-pass', (s) => s.replace('expected=a5 actual=a4 FAIL', 'expected=a5 actual=a4 PASS')],
    ['delete-recovery-block', (s) => s.replace(/COMMAND id=vvp_recovery [\s\S]*$/, '')]
  ];
  let rejected = 0;
  for (const [name, mutate] of cases) {
    try {
      validate(mutate(text), root, false);
      console.log(`NEGATIVE name=${name} rejected=0 ERROR mutation accepted`);
    } catch (error) {
      rejected++;
      console.log(`NEGATIVE name=${name} rejected=1 reason=${error.message}`);
    }
  }
  invariant(rejected === cases.length, `negative suite accepted ${cases.length - rejected} invalid logs`);
  console.log(`NEGATIVE_SUMMARY cases=${cases.length} rejected=${rejected} PASS`);
}

const args = process.argv.slice(2);
const selfMode = args.includes('--self-test');
const writeIndex = args.indexOf('--write-matrix');
const positional = writeIndex >= 0
  ? args.filter((arg, index) => index !== writeIndex && index !== writeIndex + 1 && arg !== '--self-test')
  : args.filter((arg) => arg !== '--self-test');
const logFile = positional[0];
const root = positional[1];
if (!logFile || !root) {
  console.error('usage: node scripts/check-results.mjs <tool.log> <experiment-root> [--self-test] [--write-matrix <file>]');
  process.exit(2);
}

try {
  const text = fs.readFileSync(logFile, 'utf8');
  if (selfMode) {
    selfTest(text, root);
  } else {
    const resources = validate(text, root, true);
    if (writeIndex >= 0) writeMatrix(args[writeIndex + 1], resources);
    console.log('CHECK baseline versions=3 arrays=3 normal_checks=28 fault_checks=4 fault_exit=1 recovery_exit=0 PASS');
    console.log('CHECK synthesis fixed_unpacked=PASS packed=PASS dynamic=FAIL_PARSE PASS');
  }
} catch (error) {
  console.error(`CHECK FAIL: ${error.message}`);
  process.exit(1);
}
