#!/usr/bin/env python3
"""SRAM 6T 单元读写边界：ngspice-47 LEVEL=1 教学模型的读扰动与写翻转扫描。

用法：python3 run_experiments.py [--out results]
输出：read_sweep.csv、write_sweep.csv、trip_points.csv、run1.log、波形 CSV（read_cr*.csv / write_pr*.csv）
"""
from __future__ import annotations

import argparse
import csv
import math
import shutil
import subprocess
import tempfile
from pathlib import Path

VDD = 1.2
L = 0.5
CBL = 500e-15  # 500 fF 位线电容
WD = 2.0       # 下拉 NMOS 宽 (um)
WP = 1.0       # 上拉 PMOS 宽 (um)
WA = 1.0       # 访问 NMOS 宽 (um)

HEADER = """* SRAM 6T test {tag}
.model NMOD nmos (LEVEL=1 VTO=0.4 KP=200u LAMBDA=0.05)
.model PMOD pmos (LEVEL=1 VTO=-0.4 KP=80u LAMBDA=0.05)
.model SWM SW (RON=20 ROFF=1e12 VT=0.6 VH=0.1)
Vvdd vdd 0 {vdd}
"""


def latch(wd: float, wp: float, wa: float) -> str:
    return (
        f"MP1 q qb vdd vdd PMOD W={wp}u L={L}u\n"
        f"MN1 q qb 0 0 NMOD W={wd}u L={L}u\n"
        f"MP2 qb q vdd vdd PMOD W={wp}u L={L}u\n"
        f"MN2 qb q 0 0 NMOD W={wd}u L={L}u\n"
        f"MA1 bl wl q 0 NMOD W={wa}u L={L}u\n"
        f"MA2 blb wl qb 0 NMOD W={wa}u L={L}u\n"
        f"Cbl bl 0 {CBL:e}\n"
        f"Cblb blb 0 {CBL:e}\n"
    )


def run_ngspice(netlist: str, workdir: Path, name: str):
    cir = workdir / f"{name}.cir"
    cir.write_text(netlist, encoding="utf-8")
    proc = subprocess.run(["ngspice", "-b", str(cir)], capture_output=True, text=True, timeout=120)
    if proc.returncode != 0:
        raise RuntimeError(f"ngspice failed for {name}:\n{proc.stderr}\n{proc.stdout}")
    return proc.stdout + proc.stderr


def read_wave(path: Path):
    rows = []
    with path.open(encoding="utf-8") as fh:
        lines = [ln.strip() for ln in fh if ln.strip()]
    # ngspice wrdata with wr_vecnames: first line names (last line = time header?)
    header = lines[0].split()
    for ln in lines[1:]:
        cells = ln.split()
        if len(cells) != len(header):
            continue
        rows.append({h: float(v) for h, v in zip(header, cells)})
    rows.sort(key=lambda r: r["time"])
    return rows, header


def trip_point(wd, wp, workdir: Path, tag: str):
    net = HEADER.format(tag=f"trip {tag}", vdd=VDD) + f"""MP1 out in vdd vdd PMOD W={wp}u L={L}u
MN1 out in 0 0 NMOD W={wd}u L={L}u
Vin in 0 0
.control
dc Vin 0 {VDD} 0.005
wrdata {workdir}/trip_{tag}.txt v(out)
.endc
.end
"""
    out = run_ngspice(net, workdir, f"trip_{tag}")
    vals = []
    for ln in (workdir / f"trip_{tag}.txt").read_text().splitlines()[1:]:
        cells = ln.split()
        if len(cells) >= 2:
            vals.append((float(cells[0]), float(cells[1])))
    vm = None
    for (x0, y0), (x1, y1) in zip(vals, vals[1:]):
        d0, d1 = y0 - x0, y1 - x1
        if d0 == 0:
            vm = x0
            break
        if d0 * d1 <= 0:
            vm = x0 + (x1 - x0) * (0 - d0) / (d1 - d0)
            break
    return vm, out


def read_case(wd, wa, workdir: Path):
    """读：存储 0（q=0, qb=VDD）；预充 BL/BLB 到 VDD，1ns 撤预充并开字线 1ns。"""
    tag = f"read_wd{wd}_wa{wa}"
    net = HEADER.format(tag=tag, vdd=VDD) + latch(wd, WP, wa) + f"""Vpre pre 0 PULSE({VDD} 0 1n 0.05n 0.05n 6n 12n)
S1 bl vdd pre 0 SWM
S2 blb vdd pre 0 SWM
Vwl wl 0 PULSE(0 {VDD} 1n 0.05n 0.05n 1.0n 12n)
.nodeset v(q)=0 v(qb)={VDD}
.control
set wr_singlescale
set wr_vecnames
tran 0.01n 4n
wrdata {workdir}/{tag}.txt v(q) v(qb) v(bl) v(blb) v(wl)
.endc
.end
"""
    log = run_ngspice(net, workdir, tag)
    rows, _ = read_wave(workdir / f"{tag}.txt")
    win = [r for r in rows if 1.0e-9 <= r["time"] <= 2.2e-9]
    vq_max = max(r["v(q)"] for r in win)
    delta_bl = VDD - min(r["v(bl)"] for r in win)
    final = rows[-1]
    flipped = final["v(qb)"] < 0.5 * VDD
    return {
        "wd": wd, "wa": wa, "cr": wd / wa,
        "vq_max_v": vq_max, "delta_bl_v": delta_bl,
        "bl_end_min_v": min(r["v(bl)"] for r in win),
        "q_final_v": final["v(q)"], "qb_final_v": final["v(qb)"],
        "flipped": flipped,
    }, rows, log


def write_case(wd, wp, wa, workdir: Path):
    """写 0：存储 1（q=VDD, qb=0）；1ns 字线开，BL 经 200Ω 写驱动器拉 0、BLB=1.2V，脉宽 2ns。"""
    tag = f"write_wd{wd}_wp{wp}_wa{wa}"
    net = HEADER.format(tag=tag, vdd=VDD) + latch(wd, wp, wa) + f"""Vpre pre 0 PULSE({VDD} 0 0.2n 0.05n 0.05n 8n 12n)
S1 bl vdd pre 0 SWM
S2 blb vdd pre 0 SWM
Vblr blrw 0 0
Rbl bl blrw 200
Vblbr blbrw 0 {VDD}
Rblb blb blbrw 200
Vwl wl 0 PULSE(0 {VDD} 1n 0.05n 0.05n 2.0n 12n)
.nodeset v(q)={VDD} v(qb)=0
.control
set wr_singlescale
set wr_vecnames
tran 0.01n 4n
wrdata {workdir}/{tag}.txt v(q) v(qb) v(bl) v(blb) v(wl)
.endc
.end
"""
    log = run_ngspice(net, workdir, tag)
    rows, _ = read_wave(workdir / f"{tag}.txt")
    win = [r for r in rows if 1.0e-9 <= r["time"] <= 3.2e-9]
    final = rows[-1]
    # 写成功判定：3ns 末 q 落到 0.2*VDD 以下且 qb 升到 0.8*VDD 以上
    success = final["v(q)"] < 0.2 * VDD and final["v(qb)"] > 0.8 * VDD
    t_cross = None
    for r in win:
        if r["v(q)"] < 0.5 * VDD:
            t_cross = (r["time"] - 1.0e-9) * 1e9
            break
    return {
        "wd": wd, "wp": wp, "wa": wa, "pr": wp / wa,
        "q_final_v": final["v(q)"], "qb_final_v": final["v(qb)"],
        "t_flip_ns": t_cross if t_cross is not None else "",
        "success": success,
    }, rows, log


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent / "results"))
    args = ap.parse_args()
    outdir = Path(args.out)
    outdir.mkdir(parents=True, exist_ok=True)
    workdir = Path(tempfile.mkdtemp(prefix="sram6t-"))
    log_parts = []
    try:
        # 1) 反相器翻转阈值 VM（不同 Wd/Wp）
        trip_rows = []
        for wp in (0.5, 1.0, 1.5, 2.0, 3.0):
            vm, log = trip_point(WD, wp, workdir, f"wd{WD}_wp{wp}")
            trip_rows.append({"wd": WD, "wp": wp, "vm_v": vm})
            log_parts.append(log)
        with (outdir / "trip_points.csv").open("w", newline="") as fh:
            w = csv.DictWriter(fh, fieldnames=["wd", "wp", "vm_v"])
            w.writeheader(); w.writerows(trip_rows)

        # 2) 读扫描：CR = Wd / Wa
        read_rows = []
        for wa in (12.0, 10.0, 8.0, 6.0, 3.0, 2.0, 1.333, 1.0, 0.8, 0.5):
            rec, rows, log = read_case(WD, wa, workdir)
            read_rows.append(rec)
            log_parts.append(log)
            if True:
                with (outdir / f"read_cr{rec['cr']:.2f}.csv").open("w", newline="") as fh:
                    w = csv.writer(fh)
                    w.writerow(["time_s", "q_v", "qb_v", "bl_v", "blb_v", "wl_v"])
                    for r in rows:
                        w.writerow([r["time"], r["v(q)"], r["v(qb)"], r["v(bl)"], r["v(blb)"], r["v(wl)"]])
        with (outdir / "read_sweep.csv").open("w", newline="") as fh:
            w = csv.DictWriter(fh, fieldnames=list(read_rows[0].keys()))
            w.writeheader(); w.writerows(read_rows)

        # 3) 写扫描：PR = Wp / Wa（Wa 固定 1u，Wd 固定 2u）
        write_rows = []
        for wp in (0.5, 1.0, 1.5, 2.0, 3.0, 4.0, 6.0, 10.0, 15.0, 20.0, 30.0):
            rec, rows, log = write_case(WD, wp, WA, workdir)
            write_rows.append(rec)
            log_parts.append(log)
            with (outdir / f"write_pr{rec['pr']:.2f}.csv").open("w", newline="") as fh:
                w = csv.writer(fh)
                w.writerow(["time_s", "q_v", "qb_v", "bl_v", "blb_v", "wl_v"])
                for r in rows:
                    w.writerow([r["time"], r["v(q)"], r["v(qb)"], r["v(bl)"], r["v(blb)"], r["v(wl)"]])
        with (outdir / "write_sweep.csv").open("w", newline="") as fh:
            w = csv.DictWriter(fh, fieldnames=list(write_rows[0].keys()))
            w.writeheader(); w.writerows(write_rows)

        summary = [
            "$ python3 run_experiments.py",
            "ngspice-47; LEVEL=1; VDD=1.2 V; L=0.5 um; Cbl=Cblb=500 fF",
        ]
        summary.append("== SRAM 6T read sweep ==")
        for r in read_rows:
            summary.append(f"CR={r['cr']:.2f} (Wd={r['wd']}um Wa={r['wa']}um): vq_max={r['vq_max_v']:.4f} V delta_bl={r['delta_bl_v']:.4f} V flipped={r['flipped']} q_final={r['q_final_v']:.4f} qb_final={r['qb_final_v']:.4f}")
        summary.append("== SRAM 6T write sweep ==")
        for r in write_rows:
            summary.append(f"PR={r['pr']:.2f} (Wp={r['wp']}um Wa={r['wa']}um): q_final={r['q_final_v']:.4f} V qb_final={r['qb_final_v']:.4f} V t_flip={r['t_flip_ns']} ns success={r['success']}")
        summary.append("== inverter trip VM (Wd=2um) ==")
        for r in trip_rows:
            summary.append(f"Wp={r['wp']}um: VM={r['vm_v']:.4f} V")
        text = "\n".join(summary) + "\n"
        (outdir / "run1.log").write_text(text, encoding="utf-8")
        print(text)
        for row in read_rows[:0]:
            pass
    finally:
        shutil.rmtree(workdir, ignore_errors=True)


if __name__ == "__main__":
    main()
