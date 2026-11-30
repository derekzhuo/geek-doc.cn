import fs from 'node:fs';

const [file, expectedCase, expectedRunId] = process.argv.slice(2);
if (!file || !expectedCase || !expectedRunId) {
  console.error('USAGE node verify.mjs <sim.log> <case> <run-id>');
  process.exit(2);
}

function reject(message, code = 2) {
  console.log(`VERIFY_REJECT case=${expectedCase} reason=${message}`);
  process.exit(code);
}

if (!fs.existsSync(file) || fs.statSync(file).size === 0) {
  reject('empty_log');
}
const text = fs.readFileSync(file, 'utf8');
const lines = text.split(/\r?\n/).filter(Boolean);
const headers = lines.filter((line) => line.startsWith('RUN '));
if (headers.length !== 1) reject('missing_or_duplicate_run_header');
const header = headers[0].match(/^RUN case=(\S+) run_id=(\S+)$/);
if (!header) reject('bad_run_header');
if (header[1] !== expectedCase) reject('wrong_case');
if (header[2] !== expectedRunId) reject('stale_or_wrong_run_id');

const vectors = [
  { index: 0, enable: 0, valid: 0, data: 0 },
  { index: 1, enable: 1, valid: 0, data: 5 },
  { index: 2, enable: 0, valid: 1, data: 7 },
  { index: 3, enable: 1, valid: 1, data: 7 },
  { index: 4, enable: 1, valid: 1, data: 255 },
  { index: 5, enable: 0, valid: 1, data: 9 },
  { index: 6, enable: 1, valid: 0, data: 11 },
  { index: 7, enable: 1, valid: 1, data: 3 },
];
const addedReady = expectedCase.startsWith('add_');
const gain = 2;
const observations = new Map();
for (const line of lines) {
  if (!line.startsWith('OBS ')) continue;
  const match = line.match(/^OBS index=(\d+) enable=(\d+) valid=(\d+) data=(\d+) result_valid=([01xz]) result=([0-9a-fA-FxzXZ]+)$/);
  if (!match) reject('malformed_observation');
  const item = {
    index: Number(match[1]),
    enable: Number(match[2]),
    valid: Number(match[3]),
    data: Number(match[4]),
    result_valid: match[5].toLowerCase(),
    result: match[6].toLowerCase(),
  };
  if (observations.has(item.index)) reject(`duplicate_index_${item.index}`);
  observations.set(item.index, item);
}
if (observations.size !== vectors.length) {
  reject(`observation_count_${observations.size}_expected_${vectors.length}`);
}

const mismatches = [];
for (const vector of vectors) {
  const actual = observations.get(vector.index);
  if (!actual) reject(`missing_index_${vector.index}`);
  for (const key of ['enable', 'valid', 'data']) {
    if (actual[key] !== vector[key]) reject(`stimulus_mismatch_${vector.index}_${key}`);
  }
  const expectedValid = vector.valid;
  const expectedResult = vector.valid && vector.enable ? vector.data * gain : 0;
  const expectedHex = expectedResult.toString(16).padStart(4, '0');
  if (actual.result_valid !== String(expectedValid)) {
    mismatches.push(`${vector.index}:result_valid:${actual.result_valid}!=${expectedValid}`);
  }
  if (actual.result !== expectedHex) {
    mismatches.push(`${vector.index}:result:${actual.result}!=${expectedHex}`);
  }
}

const selfReports = lines.filter((line) => line.startsWith('SELF_REPORT '));
if (selfReports.length > 1) reject('duplicate_self_report');
if (selfReports.length === 1) {
  const report = selfReports[0].match(/^SELF_REPORT pass=(\d+)$/);
  if (!report) reject('bad_self_report');
  const independentPass = vectors.length * 2 - mismatches.length;
  if (Number(report[1]) !== independentPass) {
    reject(`wrong_pass_count_${report[1]}_independent_${independentPass}`);
  }
}

const faultSignatures = {
  swap_positional: ['1:result_valid', '2:result_valid', '5:result_valid', '6:result_valid'],
  param_named: ['3:result', '4:result', '7:result'],
  param_positional: ['3:result', '4:result', '7:result'],
};
const isFault = Object.hasOwn(faultSignatures, expectedCase)
  || expectedCase === 'missing_named'
  || expectedCase === 'missing_positional'
  || expectedCase === 'add_named_legacy'
  || expectedCase === 'add_positional_legacy';

if (isFault) {
  if (mismatches.length === 0) reject('fault_did_not_trigger');
  if (faultSignatures[expectedCase]) {
    const actualSignature = mismatches.map((item) => item.split(':').slice(0, 2).join(':'));
    if (JSON.stringify(actualSignature) !== JSON.stringify(faultSignatures[expectedCase])) {
      reject(`wrong_fault_signature_${actualSignature.join(',')}`);
    }
  }
  console.log(`VERIFY_EXPECTED_FAIL case=${expectedCase} observations=${observations.size} mismatches=${mismatches.length}`);
  console.log(`FAULT_SIGNATURE ${mismatches.join(' ')}`);
  process.exit(1);
}
if (mismatches.length !== 0) {
  console.log(`VERIFY_FAIL case=${expectedCase} observations=${observations.size} mismatches=${mismatches.length}`);
  console.log(`MISMATCH ${mismatches.join(' ')}`);
  process.exit(1);
}
console.log(`VERIFY_PASS case=${expectedCase} observations=${observations.size} fields=${observations.size * 2} mismatches=0`);
