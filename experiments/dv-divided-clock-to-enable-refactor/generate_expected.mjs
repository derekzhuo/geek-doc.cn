import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { buildExpected, expectedCsv, SPEC } from './reference.mjs';

const outputDir = process.argv[2];
if (!outputDir) {
  console.error('usage: node generate_expected.mjs <output-directory>');
  process.exit(2);
}

mkdirSync(outputDir, { recursive: true });
const rows = buildExpected();
writeFileSync(join(outputDir, 'expected.csv'), expectedCsv(rows));

const packed = rows.map((row) => {
  const value = ((row.seq & 0xff) << 2) | (row.event << 1) | row.pulse;
  return value.toString(16).padStart(3, '0');
});
writeFileSync(join(outputDir, 'expected.mem'), `${packed.join('\n')}\n`);

console.log(`REFERENCE cycles=${SPEC.cycles} divide=${SPEC.divide} ce_phase=${SPEC.cePhase} reset_phase=${SPEC.resetPhase}`);
console.log(`REFERENCE first_edge_ns=${SPEC.firstEdgeNs} clock_period_ns=${SPEC.clockPeriodNs} events=${rows.at(-1).seq}`);
