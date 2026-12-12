#!/usr/bin/env python3
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / "results"


def require(condition: bool, message: str):
    if not condition:
        raise SystemExit(f"validate failed: {message}")


def main():
    tsv = (RESULTS / "bench.tsv").read_text(encoding="utf-8").splitlines()
    require(len(tsv) == 22, "bench.tsv must contain one header and 21 runs")
    rows = [line.split() for line in tsv[1:]]
    require(len(rows) == 21, "expected 21 benchmark rows")

    by_mode = {mode: [] for mode in ("notrace", "vcd", "fst")}
    for mode, round_id, wall_ms, cycles, signature, size_text in rows:
        require(mode in by_mode, f"unknown mode {mode}")
        require(float(wall_ms) > 0, f"non-positive wall time: {wall_ms}")
        require(cycles == "300000", f"unexpected cycles: {cycles}")
        by_mode[mode].append((int(round_id), signature, int(size_text)))

    for mode, items in by_mode.items():
        require(len(items) == 7, f"{mode} needs 7 rounds")
        require([item[0] for item in items] == list(range(1, 8)), f"{mode} round ids must be 1..7")

    signatures = {item[1] for items in by_mode.values() for item in items}
    require(len(signatures) == 1, f"all modes must share one signature, got {signatures}")

    notrace_sizes = {item[2] for item in by_mode["notrace"]}
    vcd_sizes = [item[2] for item in by_mode["vcd"]]
    fst_sizes = [item[2] for item in by_mode["fst"]]
    require(notrace_sizes == {0}, "notrace runs must not create waveform files")
    require(all(size > 0 for size in vcd_sizes), "VCD runs must create non-empty files")
    require(all(size > 0 for size in fst_sizes), "FST runs must create non-empty files")
    require(all(v > f for v, f in zip(vcd_sizes, fst_sizes)), "VCD must be larger than FST in this workload")

    summary = (RESULTS / "bench-summary.txt").read_text(encoding="utf-8")
    for mode in by_mode:
        require(mode in summary, f"summary missing mode {mode}")
    for log_name in ("run-notrace.log", "run-vcd.log", "run-fst.log", "build.log", "env.log"):
        log_path = RESULTS / log_name
        require(log_path.exists() and log_path.stat().st_size > 0, f"missing or empty {log_name}")

    print("validate ok: three trace modes, signatures, seven rounds, sizes and evidence logs passed")


if __name__ == "__main__":
    main()
