// 从 results/edge_detector.vcd 摘出 300–450 ns 关键波形跳变（毛刺、连续边沿）
import { readFileSync } from 'node:fs'

const vcd = readFileSync('results/edge_detector.vcd', 'utf8')
const ids = {}
for (const m of vcd.matchAll(/^\$var \w+ \d+ (\S+) (\S+) \$end$/gm)) ids[m[2]] = m[1]
const want = ['async_in', 'sync_level', 'rise_pulse', 'fall_pulse', 'direct_rise']
const nameOf = Object.fromEntries(want.map(w => [ids[w], w]))

let t = 0
for (const line of vcd.split('\n')) {
  if (line[0] === '#') { t = Number(line.slice(1)); continue }
  if (!line || line[0] === '$') continue
  const p = line.split(' ')
  const val = p.length >= 2 ? p[0] : line.slice(0, -1)
  const id = p.length >= 2 ? p[1] : line.slice(-1)
  if (id in nameOf && t >= 300000 && t <= 450000) {
    console.log(`T=${String(t / 1000).padStart(3)} ns  ${nameOf[id].padEnd(11)} -> ${val}`)
  }
}
