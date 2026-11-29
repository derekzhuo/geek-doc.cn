import fs from 'node:fs';
import path from 'node:path';
import { CONFIGS, MAX_STEPS, configTraces } from './model.mjs';

const outputDir = process.argv[2];
if (!outputDir) throw new Error('usage: node make_reference.mjs <output-dir>');
fs.mkdirSync(outputDir, { recursive: true });

for (const configName of Object.keys(CONFIGS)) {
  const traces = configTraces(configName);
  const stateWords = [];
  const metaWords = [];
  for (const trace of traces) {
    const states = Array(MAX_STEPS + 1).fill(0);
    trace.statesWithRepeat.forEach((state, step) => { states[step] = state; });
    stateWords.push(...states.map(value => value.toString(16)));
    const packed = BigInt(trace.firstRepeat)
      | (BigInt(trace.transient) << 8n)
      | (BigInt(trace.period) << 16n)
      | (BigInt(trace.ringId) << 24n)
      | (BigInt(trace.cycleMask) << 32n)
      | (BigInt(trace.visitedMask) << 48n);
    metaWords.push(packed.toString(16).padStart(16, '0'));
  }
  fs.writeFileSync(path.join(outputDir, `${configName}-states.memh`), `${stateWords.join('\n')}\n`);
  fs.writeFileSync(path.join(outputDir, `${configName}-meta.memh`), `${metaWords.join('\n')}\n`);
  console.log(`REFERENCE config=${configName} polynomial=${CONFIGS[configName].polynomial.join(',')} seeds=16 state_words=${stateWords.length}`);
}
