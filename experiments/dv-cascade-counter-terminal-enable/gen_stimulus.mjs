import { writeFileSync } from 'node:fs';

const directed = [
  ['HOLD_AFTER_RESET', 0, 0, 0x00],
  ['FIRST_COUNT',      0, 1, 0x00],
  ['DISABLE_HOLD',     0, 0, 0x00],
  ['LOAD_0D',          1, 0, 0x0d],
  ['TO_0E',            0, 1, 0x00],
  ['TO_0F',            0, 1, 0x00],
  ['WRAP_TO_10',       0, 1, 0x00],
  ['LOAD_0E',          1, 1, 0x0e],
  ['DISABLE_AT_0E',    0, 0, 0x00],
  ['ENABLE_FROM_0E',   0, 1, 0x00],
  ['LOAD_FD',          1, 0, 0xfd],
  ['TO_FE',            0, 1, 0x00],
  ['TO_FF',            0, 1, 0x00],
  ['WRAP_TO_00',       0, 1, 0x00],
  ['LOAD_FF',          1, 1, 0xff],
  ['DISABLE_AT_FF',    0, 0, 0x00],
  ['ENABLE_AT_FF',     0, 1, 0x00],
  ['LOAD_0F',          1, 0, 0x0f],
  ['HOLD_0F',          0, 0, 0x00],
  ['WRAP_0F',          0, 1, 0x00],
  ['LOAD_ZERO',        1, 0, 0x00],
];

const rows = directed.map(([name, load, en, value], index) => ({
  id: index + 1,
  phase: 'DIRECTED',
  name,
  load,
  en,
  value,
}));
for (let i = 1; i <= 256; i += 1) {
  rows.push({
    id: rows.length + 1,
    phase: 'PERIOD',
    name: `FREE_RUN_${String(i).padStart(3, '0')}`,
    load: 0,
    en: 1,
    value: 0,
  });
}

const [hexPath, csvPath] = process.argv.slice(2);
if (!hexPath || !csvPath) {
  throw new Error('usage: node gen_stimulus.mjs <stimulus.hex> <stimulus.csv>');
}
const hex = rows.map((row) => {
  const word = (row.load << 9) | (row.en << 8) | row.value;
  return `${word.toString(16).padStart(3, '0')} // id=${row.id} ${row.name}`;
}).join('\n');
const csv = [
  'id,phase,name,load,en,value',
  ...rows.map((row) => [
    row.id,
    row.phase,
    row.name,
    row.load,
    row.en,
    row.value.toString(16).padStart(2, '0'),
  ].join(',')),
].join('\n');
writeFileSync(hexPath, `${hex}\n`);
writeFileSync(csvPath, `${csv}\n`);
console.log(`STIMULUS rows=${rows.length} directed=${directed.length} period=256`);
