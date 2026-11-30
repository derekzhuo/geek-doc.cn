import fs from 'node:fs';

const [leftFile, rightFile] = process.argv.slice(2);
if (!leftFile || !rightFile) {
  console.error('USAGE node compare-obs.mjs <left.log> <right.log>');
  process.exit(2);
}
function observations(file) {
  if (!fs.existsSync(file) || fs.statSync(file).size === 0) return null;
  return fs.readFileSync(file, 'utf8')
    .split(/\r?\n/)
    .filter((line) => line.startsWith('OBS '));
}
const left = observations(leftFile);
const right = observations(rightFile);
if (!left?.length || !right?.length) {
  console.log('RECOVERY_CMP_FAIL empty_observations');
  process.exit(2);
}
if (JSON.stringify(left) !== JSON.stringify(right)) {
  console.log(`RECOVERY_CMP_FAIL left=${left.length} right=${right.length}`);
  process.exit(1);
}
console.log(`RECOVERY_CMP_PASS observations=${left.length} identical=1`);
