export const WIDTH = 4;
export const MAX_STEPS = 16;

// Polynomial coefficients are the source of truth here. For
// x^4+c3*x^3+c2*x^2+c1*x+c0, ci selects q[i] in the feedback XOR.
export const CONFIGS = {
  primitive: { polynomial: [4, 3, 0] },
  nonprimitive: { polynomial: [4, 3, 2, 0] }
};

export function tapMask(configName) {
  const config = CONFIGS[configName];
  if (!config) throw new Error(`unknown configuration: ${configName}`);
  return config.polynomial
    .filter(degree => degree !== WIDTH)
    .reduce((mask, degree) => mask | (1 << degree), 0);
}

export function nextState(state, configName) {
  const mask = tapMask(configName);
  let feedback = 0;
  for (let bit = 0; bit < WIDTH; bit++) {
    if (((mask >>> bit) & 1) !== 0) feedback ^= (state >>> bit) & 1;
  }
  return (feedback << (WIDTH - 1)) | (state >>> 1);
}

export function traceSeed(seed, configName) {
  const path = [];
  let state = seed;
  while (!path.includes(state)) {
    path.push(state);
    if (path.length > MAX_STEPS) throw new Error(`no repeat within ${MAX_STEPS} steps`);
    state = nextState(state, configName);
  }
  const transient = path.indexOf(state);
  const cycle = path.slice(transient);
  const maskOf = states => states.reduce((mask, value) => mask | (1 << value), 0);
  return {
    seed,
    path,
    statesWithRepeat: [...path, state],
    firstRepeat: path.length,
    transient,
    period: path.length - transient,
    ringId: Math.min(...cycle),
    cycleMask: maskOf(cycle),
    visitedMask: maskOf(path)
  };
}

export function configTraces(configName) {
  return Array.from({ length: 1 << WIDTH }, (_, seed) => traceSeed(seed, configName));
}

export function popcount16(mask) {
  let count = 0;
  for (let bit = 0; bit < 16; bit++) count += (mask >>> bit) & 1;
  return count;
}

export function ringRows(configName) {
  const rings = new Map();
  for (const trace of configTraces(configName)) {
    if (!rings.has(trace.ringId)) {
      rings.set(trace.ringId, {
        config: configName,
        ringId: trace.ringId,
        period: trace.period,
        members: popcount16(trace.cycleMask),
        cycleMask: trace.cycleMask
      });
    }
  }
  return [...rings.values()];
}

export function hex4(value) {
  return value.toString(16).padStart(4, '0');
}
