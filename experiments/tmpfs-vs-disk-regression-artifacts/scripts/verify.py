#!/usr/bin/env python3
import argparse
import csv
import json
import math
import statistics
from pathlib import Path

MODES = ["disk-buffered", "disk-synced", "tmpfs-buffered", "tmpfs-synced"]


def read_csv(path):
    with path.open(newline="") as source:
        return list(csv.DictReader(source))


def close_enough(actual, expected, tolerance=0.002):
    return math.isclose(float(actual), float(expected), abs_tol=tolerance,
                        rel_tol=1e-6)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", required=True, type=Path)
    args = parser.parse_args()
    root = args.results

    manifest = json.loads((root / "manifest.json").read_text())
    rounds = int(manifest["rounds"])
    files = int(manifest["files"])
    file_mib = int(manifest["file_mib"])
    capacity_files = int(manifest["capacity_files"])
    file_bytes = file_mib * 1024 * 1024
    total_bytes = files * file_bytes
    capacity_bytes = capacity_files * file_bytes
    assert rounds > 0 and files > 0 and file_mib > 0
    assert total_bytes == int(manifest["total_bytes"])
    assert manifest["tmpfs_fstype"] == "tmpfs"
    assert manifest["disk_fstype"] != "tmpfs"
    assert manifest["cgroup_memory_max"] > 0
    print(f"CHECK manifest: {rounds} rounds x {files} files x {file_mib}MiB; "
          f"capacity={capacity_files} files; disk={manifest['disk_fstype']}")

    runs = read_csv(root / "runs.csv")
    assert len(runs) == rounds * len(MODES), (len(runs), rounds * len(MODES))
    for mode in MODES:
        rows = [row for row in runs if row["mode"] == mode]
        assert len(rows) == rounds, (mode, len(rows))
        assert {int(row["round"]) for row in rows} == set(range(1, rounds + 1))
        assert all(int(row["rc"]) == 0 for row in rows)
        assert all(int(row["files"]) == files for row in rows)
        assert all(int(row["total_bytes"]) == total_bytes for row in rows)
        assert all(float(row["write_ms"]) > 0 for row in rows)
        assert all(float(row["read_ms"]) > 0 for row in rows)
        assert all(float(row["sync_ms"]) >= 0 for row in rows)
        assert all(int(row["baseline_current"]) > 0 for row in rows)
        assert all(int(row["sampled_peak_current"]) >= int(row["baseline_current"])
                   for row in rows)
        assert all(len(row["aggregate_fnv"]) == 16 for row in rows)
        hashes = {row["aggregate_fnv"] for row in rows}
        assert len(hashes) == 1, (mode, hashes)
        for row in rows:
            expected_rate = total_bytes / (float(row["write_ms"]) / 1000.0) / (1024 * 1024)
            assert close_enough(row["write_to_close_mib_s"], expected_rate, 0.002)
            if mode.endswith("buffered"):
                assert float(row["sync_ms"]) == 0
            else:
                assert float(row["sync_ms"]) >= 0
        print(f"CHECK {mode}: {rounds} runs, write median "
              f"{statistics.median(float(row['write_ms']) for row in rows):.3f}ms, "
              f"FNV {next(iter(hashes))}")

    tmpfs_rows = [row for row in runs if row["mode"].startswith("tmpfs")]
    for row in tmpfs_rows:
        shmem = int(row["after_write_shmem"])
        assert abs(shmem - total_bytes) <= 2 * 1024 * 1024, (row["mode"], shmem)
        assert int(row["after_write_current"]) > int(row["baseline_current"])
        assert int(row["post_cleanup_shmem"]) <= int(row["baseline_shmem"]) + 1024 * 1024
    print(f"CHECK tmpfs residency: after-write shmem within 2MiB of "
          f"{total_bytes} bytes; cleanup released it across {len(tmpfs_rows)} runs")

    summary = read_csv(root / "summary.csv")
    assert len(summary) == len(MODES)
    assert [row["mode"] for row in summary] == MODES
    for row in summary:
        rows = [item for item in runs if item["mode"] == row["mode"]]
        assert int(row["rounds"]) == rounds
        assert int(row["total_bytes"]) == total_bytes
        for key in ("write_ms", "sync_ms", "read_ms"):
            expected = statistics.median(float(item[key]) for item in rows)
            assert close_enough(row[f"{key}_median"], expected), (row["mode"], key)
        expected_min = min(float(item["write_ms"]) for item in rows)
        expected_max = max(float(item["write_ms"]) for item in rows)
        assert close_enough(row["write_ms_min"], expected_min)
        assert close_enough(row["write_ms_max"], expected_max)
        expected_peak = statistics.median(float(item["peak_delta_mib"]) for item in rows)
        assert close_enough(row["peak_delta_mib_median"], expected_peak)
    print("CHECK summary: medians, ranges, rates and peak-memory columns recomputed")

    capacity = read_csv(root / "capacity.csv")
    assert len(capacity) == 2
    by_target = {row["target"]: row for row in capacity}
    assert set(by_target) == {"disk", "tmpfs"}
    disk = by_target["disk"]
    assert int(disk["rc"]) == 0 and int(disk["errno"]) == 0
    assert int(disk["completed_files"]) == capacity_files
    assert int(disk["observed_files"]) == capacity_files
    assert int(disk["observed_bytes"]) == capacity_bytes
    print(f"CHECK disk capacity control: {capacity_files} files, "
          f"{capacity_bytes} bytes, rc=0 and all files observed")

    tmpfs = by_target["tmpfs"]
    assert int(tmpfs["rc"]) == 3
    assert int(tmpfs["expected_rc"]) == 3
    assert int(tmpfs["errno"]) == 28
    completed = int(tmpfs["completed_files"])
    failed_file = int(tmpfs["failed_file"])
    partial = int(tmpfs["partial_bytes"])
    written = int(tmpfs["bytes_written"])
    assert 0 <= completed < capacity_files
    assert failed_file == completed
    assert 0 <= partial <= file_bytes
    assert written == completed * file_bytes + partial
    assert int(tmpfs["observed_bytes"]) == written
    assert int(tmpfs["observed_files"]) in (completed, completed + 1)
    assert int(tmpfs["free_after_failure_bytes"]) < int(tmpfs["free_before_bytes"])
    assert int(tmpfs["free_after_cleanup_bytes"]) >= int(tmpfs["free_before_bytes"]) - 1024 * 1024
    print(f"CHECK tmpfs ENOSPC: {completed} complete files, {partial} partial bytes, "
          f"errno=28, observed={written} bytes; cleanup restored free space")

    pressure_path = root / "pressure" / "pressure.csv"
    if pressure_path.exists():
        pressure_manifest = json.loads(
            (root / "pressure" / "pressure-manifest.json").read_text())
        pressure = read_csv(pressure_path)
        pressure_rounds = int(pressure_manifest["rounds"])
        assert len(pressure) == pressure_rounds * 2
        for target in ("disk", "tmpfs"):
            rows = [row for row in pressure if row["target"] == target]
            assert len(rows) == pressure_rounds
            assert all(int(row["writer_rc"]) == 0 for row in rows)
            assert all(int(row["artifacts"]) == 32 for row in rows)
            assert all(row["container_running"] == "true" for row in rows)
            if target == "disk":
                assert all(int(row["hog_rc"]) == 0 for row in rows)
                assert all(int(row["after_oom_kill_events"]) == 0 for row in rows)
                assert all(int(row["after_max_events"]) > 0 for row in rows)
            else:
                assert all(int(row["hog_rc"]) == 137 for row in rows)
                assert all(int(row["after_oom_events"]) >= 1 for row in rows)
                assert all(int(row["after_oom_kill_events"]) >= 1 for row in rows)
        print(f"CHECK memory pressure: {pressure_rounds} rounds per target at "
              f"{pressure_manifest['memory_limit']}; disk hog rc=0 and no OOM, "
              f"tmpfs hog rc=137 and oom_kill>=1; 32 artifacts remained observable")

    print(f"VERIFY ALL-OK: {len(runs)} normal runs, 4 modes, "
          f"capacity {capacity_files} files per target")


if __name__ == "__main__":
    main()
