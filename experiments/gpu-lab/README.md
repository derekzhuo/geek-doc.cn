# gpu-lab：CUDA 机制的可复算模型脚本

> 说明：本目录存放纯 Python 的整数/状态复算脚本，**是模型/计算脚本，不是 GPU 实测数据**。本机无 NVIDIA GPU，不提供任何设备耗时、带宽或占用率测量。
> 动图 HTML、GIF 导出脚本、逐帧验证脚本与预览 GIF 不进本仓库。

| 脚本 | 对应文章 | 用途 |
|---|---|---|
| `warp_shuffle_reduce.py` | `gpu/beginner/gpu-b-17-warp-shuffle-reduce.md` | 按 `__shfl_down_sync` 公开语义复算 32 lane 五步蝶形规约（offset 16/8/4/2/1）的状态表，含掩码子集与漏步两项阴性对照 |
| `syncthreads_barrier.py` | `gpu/beginner/gpu-b-18-syncthreads-barrier.md` | 复算 4 warp 在 `__syncthreads()` 的到达时刻表、等待刻度、共享内存写入与闸门状态，含非均匀条件分支的阴性对照 |

## 复现

```bash
python3 experiments/gpu-lab/warp_shuffle_reduce.py
python3 experiments/gpu-lab/warp_shuffle_reduce.py --mask 0x0000ffff   # 阴性对照，退出码 1
python3 experiments/gpu-lab/warp_shuffle_reduce.py --offsets 8,4,2,1   # 阴性对照，退出码 1
python3 experiments/gpu-lab/syncthreads_barrier.py
python3 experiments/gpu-lab/syncthreads_barrier.py --participating 0,1,2  # 非均匀分支反例，退出码 1
```
