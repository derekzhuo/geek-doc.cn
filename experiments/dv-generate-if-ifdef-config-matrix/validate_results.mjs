import fs from 'node:fs';
import crypto from 'node:crypto';

const root = new URL('.', import.meta.url).pathname;
const text = fs.readFileSync(`${root}/expected.tsv`, 'utf8').trim();
const [header, ...lines] = text.split('\n');
const columns = header.split('\t');
const expected = lines.map((line) => Object.fromEntries(line.split('\t').map((v, i) => [columns[i], v])));
const cases = ['p0m0', 'p1m0', 'p0m1', 'p1m1'];
const hashes = new Set();
let comparisons = 0;
let mismatches = 0;
let failed = false;

function require(condition, message) {
  if (!condition) {
    console.error(`VALIDATION_FAIL ${message}`);
    failed = true;
  }
}

for (const name of cases) {
  const rows = expected.filter((row) => row.case === name);
  require(rows.length === 4, `${name} expected row count`);
  const csv = fs.readFileSync(`${root}/logs/${name}.csv`, 'utf8').trim().split('\n');
  require(csv[0] === 'a,b,y', `${name} CSV header`);
  require(csv.length === 5, `${name} actual row count`);
  const run = fs.readFileSync(`${root}/logs/${name}.run.log`, 'utf8');
  const pp = fs.readFileSync(`${root}/logs/${name}.pp.sv`, 'utf8');
  const mask = rows[0].mask;
  const instance = rows[0].instance;
  const kind = rows[0].kind;

  require(run.includes(`ELAB_CORE path=${instance} kind=${kind}`), `${name} selected instance`);
  require(!run.split('\n').some((line) => line.startsWith('ELAB_CORE') && !line.includes(instance)), `${name} extra core instance`);
  require(run.includes(`PREPROCESS_MASK enabled=${mask}`), `${name} macro result`);
  require(pp.includes('g_add') && pp.includes('g_xor'), `${name} preprocessing retains both generate alternatives`);
  if (mask === '1') {
    require(pp.includes('selected_a = a & 8\'h0f;'), `${name} masked source selected`);
    require(!pp.includes('selected_a = a;'), `${name} unmasked source absent`);
  } else {
    require(pp.includes('selected_a = a;'), `${name} unmasked source selected`);
    require(!pp.includes('selected_a = a & 8\'h0f;'), `${name} masked source absent`);
  }

  for (let i = 0; i < rows.length; i += 1) {
    const actual = csv[i + 1].split(',');
    const wanted = [rows[i].a, rows[i].b, rows[i].expected];
    comparisons += 1;
    if (actual.length !== 3 || actual.some((value, index) => value !== wanted[index])) {
      mismatches += 1;
      console.error(`MISMATCH case=${name} vector=${i} actual=${actual.join(',')} expected=${wanted.join(',')}`);
    }
  }
  const hash = crypto.createHash('sha256').update(fs.readFileSync(`${root}/logs/${name}.vvp`)).digest('hex');
  hashes.add(hash);
  console.log(`CASE_PASS ${name} vectors=${rows.length} mask=${mask} instance=${instance} sha256=${hash.slice(0, 16)}`);
}

require(hashes.size === 4, `four different executables, got ${hashes.size}`);
const normal = fs.readFileSync(`${root}/logs/p1m1.csv`, 'utf8');
const recovery = fs.readFileSync(`${root}/logs/recovery.csv`, 'utf8');
require(normal === recovery, 'recovery CSV byte identity');
if (failed || mismatches !== 0) {
  console.error(`MATRIX_FAIL comparisons=${comparisons} mismatches=${mismatches}`);
  process.exit(1);
}
console.log(`MATRIX_PASS cases=4 vectors=${comparisons} mismatches=${mismatches} unique_vvp=${hashes.size}`);
console.log('PREPROCESS_PASS four macro variants; each retains both generate alternatives');
console.log('ELABORATION_PASS exactly one requested core path per run');
console.log('RECOVERY_PASS recovery.csv equals p1m1.csv byte-for-byte');
