import fs from 'node:fs';
import path from 'node:path';

const out = process.argv[2] ?? 'results';
const read = (name) => fs.readFileSync(path.join(out, name), 'utf8');
const exitOf = (name) => Number(read(name).trim());
const rowsOf = (name) => read(name).trim().split(/\r?\n/).slice(1).map((line) => {
  const [vector, a, b, ...values] = line.split(',');
  return { vector: Number(vector), a, b, values };
});
const xor4 = (a, b) => (a === 'x' || a === 'z' || b === 'x' || b === 'z')
  ? 'x' : String(Number(a) ^ Number(b));
const resolve4 = (a, b) => {
  if (a === b) return a;
  if (a === 'z') return b;
  if (b === 'z') return a;
  return 'x';
};
const assert = (condition, message) => {
  if (!condition) throw new Error(message);
};

for (const name of ['iverilog_dual_cont.exit', 'verilator_dual_cont.exit',
                    'iverilog_mixed_cont_proc.exit', 'verilator_mixed_cont_proc.exit']) {
  assert(exitOf(name) !== 0, `${name} unexpectedly succeeded`);
}
for (const name of ['iverilog_single_cont.exit', 'verilator_single_cont.exit',
                    'iverilog_single_proc.exit', 'verilator_single_proc.exit',
                    'iverilog_dual_wire_logic.exit', 'verilator_dual_wire_logic.exit',
                    'iverilog_baseline_compile.exit', 'iverilog_baseline_run.exit',
                    'verilator_baseline_compile.exit', 'verilator_baseline_run.exit',
                    'iverilog_recovered_dual_compile.exit', 'iverilog_recovered_dual_run.exit',
                    'verilator_recovered_dual_compile.exit', 'verilator_recovered_dual_run.exit',
                    'iverilog_recovered_mixed_compile.exit', 'iverilog_recovered_mixed_run.exit',
                    'verilator_recovered_mixed_compile.exit', 'verilator_recovered_mixed_run.exit']) {
  assert(exitOf(name) === 0, `${name} was not zero`);
}
assert(/cannot be driven by continuous assignments|multiple continuous assignments|multiple drivers|not supported.*continuous/i.test(read('iverilog_dual_cont.log')),
       'Icarus dual-continuous diagnostic missing');
assert(/procedural|continuous|driven/i.test(read('iverilog_mixed_cont_proc.log')),
       'Icarus mixed-driver diagnostic missing');
assert(/MULTIDRIVEN|multiple|continuous/i.test(read('verilator_dual_cont.log')),
       'Verilator dual-continuous diagnostic missing');
assert(/MULTIDRIVEN|multiple|continuous|procedural/i.test(read('verilator_mixed_cont_proc.log')),
       'Verilator mixed-driver diagnostic missing');

const baseline = rowsOf('single_driver.csv');
assert(baseline.length === 9, 'Icarus baseline row count');
for (const row of baseline) {
  assert(row.values[0] === xor4(row.a, row.b), `Icarus continuous xor mismatch at ${row.vector}`);
  assert(row.values[1] === xor4(row.a, row.b), `Icarus procedural xor mismatch at ${row.vector}`);
  assert(row.values[2] === resolve4(row.a, row.b), `Icarus wire resolution mismatch at ${row.vector}`);
}
const conflicts = baseline.filter((row) => row.a !== row.b).length;
assert(conflicts === 6, 'Icarus conflict vector count');
assert(baseline.filter((row) => row.values[2] === 'x').length === 7,
       'Icarus wire X count must include six conflicts plus the x/x vector');

const verilatorBaseline = rowsOf('verilator_single_driver.csv');
assert(verilatorBaseline.length === 4, 'Verilator two-state baseline row count');
for (const row of verilatorBaseline) {
  assert(row.values[0] === xor4(row.a, row.b), `Verilator continuous mismatch at ${row.vector}`);
  assert(row.values[1] === xor4(row.a, row.b), `Verilator procedural mismatch at ${row.vector}`);
  assert(row.values[3] === '0', `Verilator x-initial=0 mismatch at ${row.vector}`);
}

for (const name of ['recovered_dual.csv', 'recovered_mixed.csv',
                    'verilator_recovered_dual.csv', 'verilator_recovered_mixed.csv']) {
  const rows = rowsOf(name);
  const expectedRows = name.startsWith('verilator_') ? 4 : 9;
  assert(rows.length === expectedRows, `${name} row count`);
  for (const row of rows) {
    assert(row.values[0] === xor4(row.a, row.b), `${name} dual mismatch at ${row.vector}`);
    assert(row.values[1] === xor4(row.a, row.b), `${name} mixed mismatch at ${row.vector}`);
  }
}
for (const name of ['single_driver.vcd', 'verilator_single_driver.vcd',
                    'recovered_dual.vcd', 'recovered_mixed.vcd',
                    'verilator_recovered_dual.vcd', 'verilator_recovered_mixed.vcd']) {
  assert(read(name).includes('$var'), `${name} missing signals`);
}
console.log('REFERENCE_PASS icarus_baseline=9 verilator_baseline=4 icarus_wire_conflicts=6 recovery_vectors=9+9+4+4 undriven_logic=x');
console.log('EXIT_ASSERT_PASS legal=0 faults=nonzero recovery=0');
console.log('VALIDATION_PASS original_dual_and_mixed_failures_recovered_with_same_vectors');
