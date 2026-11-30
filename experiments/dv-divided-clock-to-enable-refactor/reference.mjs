export const SPEC = Object.freeze({
  cycles: 24,
  divide: 4,
  cePhase: 1,
  resetPhase: 0,
  firstEdgeNs: 25,
  clockPeriodNs: 10,
});

export function buildExpected(cePhase = SPEC.cePhase) {
  let pulse = 0;
  let sequence = 0;
  const rows = [];

  for (let cycle = 0; cycle < SPEC.cycles; cycle += 1) {
    const event = cycle % SPEC.divide === cePhase ? 1 : 0;
    if (event) {
      pulse ^= 1;
      sequence += 1;
    }
    rows.push({
      cycle,
      time_ns: SPEC.firstEdgeNs + cycle * SPEC.clockPeriodNs,
      pulse,
      event,
      seq: sequence,
    });
  }
  return rows;
}

export function expectedCsv(rows) {
  const lines = ['cycle,time_ns,pulse,event,seq'];
  for (const row of rows) {
    lines.push(`${row.cycle},${row.time_ns},${row.pulse},${row.event},${row.seq}`);
  }
  return `${lines.join('\n')}\n`;
}
