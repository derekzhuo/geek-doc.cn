#!/usr/bin/env python3
"""CUDA H2D → kernel → D2H 时间线与有效带宽复算（模型/计算脚本，非 GPU 实测）。

把「有效带宽 = 搬运字节 / 总耗时」里的分母拆开看：一次典型传输除了真正在
PCIe（Peripheral Component Interconnect Express，外设部件互连高速总线）上搬数据的
时间，还包含主机提交、kernel（GPU 计算内核）执行、同步等待这些不搬数据却占
用墙钟时间的区间。同步写法把它们串成一条时间线，异步分块流水则把计算与反向
传输藏进拷贝空隙。

本脚本只做确定性算术与离散时间推进，输入全部是显式假设，不含任何 GPU 实测
延迟或带宽数字。PCIe 3.0 x16 的 15.754 GB/s 等规格值来自公开的 128b/130b
编码口径（PCI-SIG PCIe Base Spec 3.0，16 GT/s × 16 lane × 128/130 ÷ 8），
是链路层理论值，尚未扣除 TLP/DLLP 包头与流控开销。

用法：
  python3 copy_bandwidth_timeline.py
  python3 copy_bandwidth_timeline.py --json
  python3 copy_bandwidth_timeline.py --mib 512 --kernel-ms 12
"""
from __future__ import annotations

import argparse
import json
from dataclasses import asdict, dataclass

MIB = 1024 * 1024
# 公开规格口径：PCIe 3.0 x16，8 GT/s × 16 lane × (128/130) / 8
PCIE30_X16_THEORETICAL_GBS = 8.0 * 16 * (128.0 / 130.0) / 8.0  # 15.7540846...


@dataclass(frozen=True)
class Model:
    payload_mib: float = 256.0       # 每个方向搬运的字节数（H2D 与 D2H 各一份）
    chunks: int = 4                  # 异步流水的分块数
    link_payload_gbs: float = 12.0   # 假设：单方向有效链路吞吐（已扣协议开销）
    agg_duplex_gbs: float = 19.2     # 假设：H2D+D2H 双向并发总吞吐上限（1.6×单向）
    kernel_ms: float = 8.0           # 假设：全部数据的 kernel 总执行时间
    submit_ms: float = 0.15          # 假设：单次 API 提交开销
    sync_wait_ms: float = 0.25       # 假设：单次同步等待/完成回收开销
    spec_gbs: float = PCIE30_X16_THEORETICAL_GBS

    def __post_init__(self) -> None:
        if self.payload_mib <= 0 or self.chunks <= 0:
            raise ValueError('payload_mib 与 chunks 必须为正')
        if self.link_payload_gbs <= 0 or self.agg_duplex_gbs <= 0:
            raise ValueError('吞吐参数必须为正')
        if self.kernel_ms < 0 or self.submit_ms < 0 or self.sync_wait_ms < 0:
            raise ValueError('时间参数不能为负')

    @property
    def one_dir_bytes(self) -> int:
        return round(self.payload_mib * MIB)

    @property
    def total_bytes(self) -> int:
        return 2 * self.one_dir_bytes

    @property
    def chunk_bytes(self) -> int:
        return self.one_dir_bytes // self.chunks

    @property
    def chunk_kernel_ms(self) -> float:
        return self.kernel_ms / self.chunks

    @property
    def pipeline_overhead_ms(self) -> float:
        # 异步分块：首块填充两次提交 + 末块收尾一次同步等待
        return 2 * self.submit_ms + self.sync_wait_ms

    def transfer_ms(self, nbytes: int, gbs: float) -> float:
        return nbytes / (gbs * 1e9) * 1000.0


def sync_serial(m: Model) -> dict:
    """默认流同步三段式：host 提交 → H2D → 等待 → kernel → D2H → 等待，完全串行。"""
    t = 0.0
    segs = []

    def add(name: str, dur: float, lane: str, nbytes: int = 0) -> None:
        nonlocal t
        segs.append({'name': name, 'start': round(t, 4), 'end': round(t + dur, 4),
                     'dur': round(dur, 4), 'lane': lane, 'bytes': nbytes})
        t += dur

    add('提交 H2D', m.submit_ms, 'host')
    h2d = m.transfer_ms(m.one_dir_bytes, m.link_payload_gbs)
    add('H2D 传输', h2d, 'h2d', m.one_dir_bytes)
    add('等待 H2D 完成', m.sync_wait_ms, 'wait')
    add('提交 kernel', m.submit_ms, 'host')
    add('kernel 执行', m.kernel_ms, 'kernel')
    add('提交 D2H', m.submit_ms, 'host')
    add('D2H 传输', m.transfer_ms(m.one_dir_bytes, m.link_payload_gbs), 'd2h', m.one_dir_bytes)
    add('等待 D2H 完成', m.sync_wait_ms, 'wait')
    return {'scenario': 'sync', 'label': '同步串行（默认流 + 阻塞拷贝）',
            'segments': segs, 'total_ms': t}


def async_overlap(m: Model, duplex: bool) -> dict:
    """分块流水：单拷贝资源（duplex=False）或双向并发资源（duplex=True）。

    用 0.005 ms 步长推进；每个方向同一时刻至多 1 块在传、计算槽至多 1 块在跑。
    duplex=True 时 H2D 与 D2H 可反向并行，但同时活跃按 agg_duplex_gbs 公平分摊。
    主机提交与最终回收折算成固定填充/排空开销。
    """
    dt = 0.005
    # 每块状态：0=待 H2D，1=H2D 中，2=待 kernel，3=kernel 中，4=待 D2H，5=D2H 中，6=完成
    state = [0] * m.chunks
    rem = [float(m.chunk_bytes)] * m.chunks        # 传输剩余字节
    krem = [m.chunk_kernel_ms] * m.chunks          # kernel 剩余毫秒
    running = {'h2d': None, 'kernel': None, 'd2h': None}
    spans: dict[str, list[list[float]]] = {'h2d': [], 'kernel': [], 'd2h': []}
    t = 0.0
    guard = 0

    def launch(lane: str, k: int) -> None:
        spans[lane].append([t, t])
        running[lane] = k

    while any(s != 6 for s in state) and guard < 2_000_000:
        guard += 1
        # 资源空出时按块序启动下一块；非双向模式下拷贝引擎一次只服务一个方向
        if running['h2d'] is None:
            for k, s in enumerate(state):
                if s == 0:
                    state[k] = 1
                    launch('h2d', k)
                    break
        if running['kernel'] is None:
            for k, s in enumerate(state):
                if s == 2:
                    state[k] = 3
                    launch('kernel', k)
                    break
        if running['d2h'] is None and (duplex or running['h2d'] is None):
            for k, s in enumerate(state):
                if s == 4:
                    state[k] = 5
                    launch('d2h', k)
                    break

        h_on = running['h2d'] is not None
        d_on = running['d2h'] is not None
        if h_on and d_on and duplex:
            rate_h = rate_d = min(m.link_payload_gbs, m.agg_duplex_gbs / 2.0)
        else:
            rate_h = rate_d = min(m.link_payload_gbs, m.agg_duplex_gbs)

        for lane, rate in (('h2d', rate_h), ('d2h', rate_d)):
            k = running[lane]
            if k is not None:
                rem[k] -= rate * 1e9 * (dt / 1000.0)
                spans[lane][-1][1] = t + dt
        if running['kernel'] is not None:
            krem[running['kernel']] -= dt
            spans['kernel'][-1][1] = t + dt

        for lane in ('h2d', 'd2h'):
            k = running[lane]
            if k is not None and rem[k] <= 0:
                rem[k] = float(m.chunk_bytes)
                state[k] = 2 if lane == 'h2d' else 6
                running[lane] = None
        if running['kernel'] is not None and krem[running['kernel']] <= 0:
            k = running['kernel']
            krem[k] = m.chunk_kernel_ms
            state[k] = 4
            running['kernel'] = None
        t += dt

    if any(s != 6 for s in state):
        raise RuntimeError('调度未收敛，请检查输入参数')

    segs = []
    for lane in ('h2d', 'kernel', 'd2h'):
        for s0, s1 in spans[lane]:
            nbytes = m.one_dir_bytes if lane in ('h2d', 'd2h') else 0
            segs.append({'name': {'h2d': 'H2D 分块传输', 'kernel': 'kernel 分块计算',
                                  'd2h': 'D2H 分块传输'}[lane],
                         'start': round(s0, 4), 'end': round(s1, 4),
                         'dur': round(s1 - s0, 4), 'lane': lane, 'bytes': nbytes})
    segs.sort(key=lambda x: (x['start'], x['lane']))
    total = max(x['end'] for x in segs) + m.pipeline_overhead_ms
    return {'scenario': 'duplex' if duplex else 'overlap',
            'label': '异步分块流水（拷贝/计算重叠，双向串行）' if not duplex
                     else '异步分块流水（双流 + 双向 DMA 并发）',
            'segments': segs, 'total_ms': round(total, 4)}


def summarize(m: Model, r: dict) -> dict:
    total_ms = r['total_ms']
    eff = m.total_bytes / (total_ms / 1000.0) / 1e9
    return {
        'scenario': r['scenario'],
        'label': r['label'],
        'total_ms': round(total_ms, 4),
        'effective_gbs': round(eff, 4),
        'vs_spec_pct': round(eff / m.spec_gbs * 100.0, 2),
        'vs_link_pct': round(eff / m.link_payload_gbs * 100.0, 2),
        'moved_mib': round(m.total_bytes / MIB, 2),
        'segments': r['segments'],
    }


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--mib', type=float, default=256.0, help='单方向搬运量（MiB，默认 256）')
    ap.add_argument('--chunks', type=int, default=4, help='异步分块数（默认 4）')
    ap.add_argument('--link-gbs', type=float, default=12.0, help='假设单方向有效链路吞吐（GB/s）')
    ap.add_argument('--agg-gbs', type=float, default=19.2, help='假设双向并发总吞吐上限（GB/s）')
    ap.add_argument('--kernel-ms', type=float, default=8.0, help='假设 kernel 总执行时间（ms）')
    ap.add_argument('--json', action='store_true', help='输出 JSON')
    a = ap.parse_args()
    m = Model(payload_mib=a.mib, chunks=a.chunks, link_payload_gbs=a.link_gbs,
              agg_duplex_gbs=a.agg_gbs, kernel_ms=a.kernel_ms)
    rows = [summarize(m, sync_serial(m)),
            summarize(m, async_overlap(m, False)),
            summarize(m, async_overlap(m, True))]

    # 断言：同步总耗时 = 两段传输 + kernel + 3 次提交 + 2 次同步等待
    expected_sync = (2 * m.transfer_ms(m.one_dir_bytes, m.link_payload_gbs)
                     + m.kernel_ms + 3 * m.submit_ms + 2 * m.sync_wait_ms)
    assert abs(rows[0]['total_ms'] - expected_sync) < 0.01
    assert rows[0]['total_ms'] > rows[1]['total_ms'] > rows[2]['total_ms']
    for r in rows:
        assert abs(r['effective_gbs'] - m.total_bytes / (r['total_ms'] / 1000.0) / 1e9) < 0.01

    if a.json:
        print(json.dumps({'assumptions': asdict(m), 'scenarios': rows}, ensure_ascii=False, indent=2))
        return

    print(f"模型口径：H2D {m.payload_mib:g} MiB + D2H {m.payload_mib:g} MiB = {m.total_bytes / MIB:g} MiB，"
          f"PCIe 3.0 x16 理论规格 {m.spec_gbs:.3f} GB/s（128b/130b 编码后链路层值）")
    print(f"假设输入：单方向有效吞吐 {m.link_payload_gbs:g} GB/s，双向并发总上限 {m.agg_duplex_gbs:g} GB/s，"
          f"kernel 总时长 {m.kernel_ms:g} ms，提交 {m.submit_ms:g} ms/次，同步等待 {m.sync_wait_ms:g} ms/次，分块 {m.chunks}")
    print()
    print(f"{'场景':<44}{'总耗时 ms':>12}{'有效带宽 GB/s':>16}{'占规格':>9}{'占链路假设':>12}")
    for r in rows:
        print(f"{r['label']:<44}{r['total_ms']:>12.2f}{r['effective_gbs']:>16.2f}"
              f"{r['vs_spec_pct']:>8.1f}%{r['vs_link_pct']:>11.1f}%")
    print()
    print('同步串行时间线（ Lane | 起 ms | 止 ms | 时长 ms | 搬运字节 ）：')
    for s in rows[0]['segments']:
        print(f"  {s['name']:<14} {s['start']:>9.2f} → {s['end']:>9.2f}  "
              f"{s['dur']:>8.2f}  {s['bytes']:>10d} B")
    print()
    print('断言：PASS（时间线与有效带宽全部由公式/调度复算；这是模型/计算脚本，非 GPU 实测）')


if __name__ == '__main__':
    main()
