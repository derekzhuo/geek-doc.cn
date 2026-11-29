import fs from 'node:fs';
import assert from 'node:assert/strict';

const [mode, jsonPath] = process.argv.slice(2);
assert.ok(['normal', 'fault'].includes(mode), 'unknown structure mode');
const netlist = JSON.parse(fs.readFileSync(jsonPath, 'utf8'));
assert.equal(netlist.type, 'NETLIST');
const top = netlist.modulesp.find(module => module.name === 'reset_tree_two');
assert.ok(top, 'missing reset_tree_two top');
const cells = top.stmtsp.filter(statement => statement.type === 'CELL');
const names = cells.map(cell => cell.name);
const expectedNames = mode === 'fault' ? ['u_sync', 'u_out'] : ['u_sync', 'u_meta', 'u_out'];
assert.deepEqual(names, expectedNames, 'wrong instance list or synchronization depth');

const pinExpression = (cellName, pinName) => {
  const cell = cells.find(item => item.name === cellName);
  assert.ok(cell, `missing cell ${cellName}`);
  const pin = cell.pinsp.find(item => item.name === pinName);
  assert.ok(pin, `missing pin ${cellName}.${pinName}`);
  assert.equal(pin.exprp.length, 1, `complex expression at ${cellName}.${pinName}`);
  const expression = pin.exprp[0];
  assert.equal(expression.type, 'VARREF', `non-net expression at ${cellName}.${pinName}`);
  return expression.name;
};

for (const name of names) {
  assert.equal(pinExpression(name, 'clk'), 'clk', `${name} clock is not top clk`);
  assert.equal(pinExpression(name, 'rst_n'), 'rst_n', `${name} reset is not top rst_n`);
}
assert.equal(pinExpression('u_sync', 'd'), 'd');
assert.equal(pinExpression('u_sync', 'q'), 'sync_q');
if (mode === 'normal') {
  assert.equal(pinExpression('u_meta', 'd'), 'sync_q');
  assert.equal(pinExpression('u_meta', 'q'), 'meta_q');
  assert.equal(pinExpression('u_out', 'd'), 'meta_q');
} else {
  assert.equal(pinExpression('u_out', 'd'), 'sync_q', 'fault must bypass u_meta');
}
assert.equal(pinExpression('u_out', 'q'), 'q');

const ffModules = netlist.modulesp.filter(module => module.origName === 'teaching_release_ff');
assert.ok(ffModules.length >= 1, 'missing flip-flop module definitions');
for (const module of ffModules) {
  const asyncBlock = module.stmtsp.find(statement =>
    statement.type === 'ALWAYS' && statement.sentreep?.some(tree =>
      tree.sensesp?.some(sense => sense.edgeType === 'NEG' && sense.sensp?.[0]?.name === 'rst_n') &&
      tree.sensesp?.some(sense => sense.edgeType === 'POS' && sense.sensp?.[0]?.name === 'clk')
    )
  );
  assert.ok(asyncBlock, `${module.name} lacks posedge clk/negedge rst_n behavior`);
}
console.log(`STRUCTURE_OK mode=${mode} cells=${names.join(',')} sync_stages=${names.length - 1} reset_endpoints=${names.length} async_ff_modules=${ffModules.length}`);
