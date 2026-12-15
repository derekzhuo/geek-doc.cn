#!/usr/bin/env python3
import argparse
import csv
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import statistics
import subprocess
import tempfile
import time

MODES = [
    ("disk-buffered", "disk", 0),
    ("disk-synced", "disk", 1),
    ("tmpfs-buffered", "tmpfs", 0),
    ("tmpfs-synced", "tmpfs", 1),
]

RUN_FIELDS = [
    "mode", "round", "files", "file_mib", "total_bytes", "rc",
    "write_ms", "sync_ms", "read_ms", "runner_wall_ms",
    "baseline_current", "baseline_file", "baseline_shmem",
    "sampled_peak_current", "sample_count",
    "after_write_current", "after_write_file", "after_write_shmem",
    "after_read_current", "after_read_file", "after_read_shmem",
    "post_cleanup_current", "post_cleanup_file", "post_cleanup_shmem",
    "rss_max_kib", "aggregate_fnv",
    "write_to_close_mib_s", "peak_delta_mib",
]

CAPACITY_FIELDS = [
    "target", "files", "file_mib", "rc", "expected_rc", "errno", "error",
    "completed_files", "failed_file", "partial_bytes", "bytes_written",
    "observed_files", "observed_bytes", "free_before_bytes",
    "free_after_failure_bytes", "free_after_cleanup_bytes", "write_ms",
    "after_write_current", "after_write_file", "after_write_shmem",
]


def run_command(args):
    return subprocess.run(args, check=True, text=True, capture_output=True).stdout.strip()


def mount_fstype(path):
    target = str(path.resolve())
    best = None
    for line in Path("/proc/self/mountinfo").read_text().splitlines():
        fields = line.split()
        separator = fields.index("-")
        mount_point = fields[4].replace("\\040", " ")
        fstype = fields[separator + 1]
        if target == mount_point or target.startswith(mount_point.rstrip("/") + "/"):
            if best is None or len(mount_point) > len(best[0]):
                best = (mount_point, fstype)
    if best is None:
        raise RuntimeError(f"cannot determine filesystem type for {path}")
    return best[1]


def cgroup_root():
    for line in Path("/proc/mounts").read_text().splitlines():
        fields = line.split()
        if len(fields) >= 3 and fields[2] == "cgroup2":
            return Path(fields[1].replace("\\040", " "))
    fallback = Path("/sys/fs/cgroup")
    if (fallback / "memory.current").exists():
        return fallback
    raise RuntimeError("cgroup v2 memory.current is required")


def read_int(path):
    try:
        return int(Path(path).read_text().strip())
    except (OSError, ValueError):
        return -1


def read_memory_stat(root, key):
    try:
        for line in (root / "memory.stat").read_text().splitlines():
            name, value = line.split()
            if name == key:
                return int(value)
    except OSError:
        pass
    return -1


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def parse_json_output(stdout):
    lines = [line for line in stdout.splitlines() if line.strip()]
    if not lines:
        raise RuntimeError("experiment produced no JSON output")
    return json.loads(lines[-1])


def observed_tree(path):
    files = [entry for entry in path.iterdir() if entry.is_file()]
    return len(files), sum(entry.stat().st_size for entry in files)


def execute(binary, run_dir, cg, files, file_mib, sync, read, poll=True):
    baseline = read_int(cg / "memory.current")
    before_file = read_memory_stat(cg, "file")
    before_shmem = read_memory_stat(cg, "shmem")
    command = [
        str(binary), "--dir", str(run_dir), "--cgroup-root", str(cg),
        "--files", str(files), "--mib", str(file_mib),
        "--sync", str(sync), "--read", str(read),
    ]
    start = time.monotonic()
    process = subprocess.Popen(command, text=True, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE)
    peak = baseline
    samples = 0
    if poll:
        while process.poll() is None:
            current = read_int(cg / "memory.current")
            if current > peak:
                peak = current
            samples += 1
            time.sleep(0.001)
    stdout, stderr = process.communicate()
    wall_ms = (time.monotonic() - start) * 1000.0
    result = parse_json_output(stdout)
    if process.returncode != result["exit_code"]:
        raise RuntimeError("child exit code and JSON disagree")
    result["runner_wall_ms"] = wall_ms
    result["baseline_current"] = baseline
    result["sampled_peak_current"] = max(peak, result["after_write_current"],
                                         result["after_read_current"])
    result["sample_count"] = samples
    result["before_file"] = before_file
    result["before_shmem"] = before_shmem
    return result, stderr


def write_environment(path, disk_root, tmpfs_root, disk_type, tmpfs_type, cg):
    lines = [
        f"date_utc={dt.datetime.now(dt.timezone.utc).isoformat()}",
        f"kernel={platform.release()}",
        f"machine={platform.machine()}",
        f"cpu_count={os.cpu_count()}",
        f"os={run_command(['bash', '-lc', '. /etc/os-release; echo $PRETTY_NAME'])}",
        f"compiler={run_command(['g++', '--version']).splitlines()[0]}",
        f"python={platform.python_version()}",
        f"disk_root={disk_root}",
        f"disk_fstype={disk_type}",
        f"tmpfs_root={tmpfs_root}",
        f"tmpfs_fstype={tmpfs_type}",
        f"cgroup_root={cg}",
        f"memory_max={read_int(cg / 'memory.max')}",
        f"memory_swap_max={read_int(cg / 'memory.swap.max')}",
        f"memory_current={read_int(cg / 'memory.current')}",
        "",
        "[df -T]",
        run_command(["df", "-T", str(disk_root), str(tmpfs_root)]),
        "",
        "[memory.stat]",
        (cg / "memory.stat").read_text(),
    ]
    path.write_text("\n".join(lines).rstrip("\n") + "\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", required=True, type=Path)
    parser.add_argument("--binary", type=Path,
                        default=Path("build/artifact_writer"))
    parser.add_argument("--disk-root", type=Path,
                        default=Path("/tmp/tmpfs-artifact-io/disk"))
    parser.add_argument("--tmpfs-root", type=Path,
                        default=Path("/dev/shm/tmpfs-artifact-io/tmpfs"))
    parser.add_argument("--rounds", type=int, default=5)
    parser.add_argument("--files", type=int, default=32)
    parser.add_argument("--capacity-files", type=int, default=72)
    parser.add_argument("--file-mib", type=int, default=1)
    args = parser.parse_args()

    if args.rounds <= 0 or args.files <= 0 or args.capacity_files <= args.files:
        raise SystemExit("rounds/files must be positive and capacity-files must exceed files")
    if args.results.exists() and any(args.results.iterdir()):
        raise SystemExit(f"results directory is not empty: {args.results}")
    args.results.mkdir(parents=True, exist_ok=True)
    args.disk_root.mkdir(parents=True, exist_ok=True)
    args.tmpfs_root.mkdir(parents=True, exist_ok=True)

    disk_type = mount_fstype(args.disk_root)
    tmpfs_type = mount_fstype(args.tmpfs_root)
    if tmpfs_type != "tmpfs":
        raise SystemExit(f"tmpfs root has fstype {tmpfs_type}, not tmpfs")
    if disk_type == "tmpfs":
        raise SystemExit("disk root must not be on tmpfs")
    cg = cgroup_root()
    binary = args.binary.resolve()
    total_bytes = args.files * args.file_mib * 1024 * 1024

    write_environment(args.results / "environment.txt", args.disk_root,
                      args.tmpfs_root, disk_type, tmpfs_type, cg)

    run_rows = []
    with (args.results / "runs.csv").open("w", newline="") as output:
        writer = csv.DictWriter(output, lineterminator="\n", fieldnames=RUN_FIELDS)
        writer.writeheader()
        for round_number in range(1, args.rounds + 1):
            offset = (round_number - 1) % len(MODES)
            ordered_modes = MODES[offset:] + MODES[:offset]
            for mode, target, sync in ordered_modes:
                root = args.disk_root if target == "disk" else args.tmpfs_root
                run_dir = root / f"run-{round_number}"
                if run_dir.exists():
                    raise SystemExit(f"refusing to reuse existing directory: {run_dir}")
                run_dir.mkdir()
                try:
                    result, stderr = execute(binary, run_dir, cg, args.files,
                                             args.file_mib, sync, 1)
                    if result["exit_code"] != 0:
                        raise RuntimeError(f"{mode} round {round_number} failed: {result}; {stderr}")
                    observed_files, observed_bytes = observed_tree(run_dir)
                    if observed_files != args.files or observed_bytes != total_bytes:
                        raise RuntimeError("observed artifact tree does not match requested payload")
                    shutil.rmtree(run_dir)
                    row = {
                        "mode": mode,
                        "round": round_number,
                        "files": args.files,
                        "file_mib": args.file_mib,
                        "total_bytes": total_bytes,
                        "rc": result["exit_code"],
                        "write_ms": f"{result['write_ms']:.3f}",
                        "sync_ms": f"{result['sync_ms']:.3f}",
                        "read_ms": f"{result['read_ms']:.3f}",
                        "runner_wall_ms": f"{result['runner_wall_ms']:.3f}",
                        "baseline_current": result["baseline_current"],
                        "baseline_file": result["before_file"],
                        "baseline_shmem": result["before_shmem"],
                        "sampled_peak_current": result["sampled_peak_current"],
                        "sample_count": result["sample_count"],
                        "after_write_current": result["after_write_current"],
                        "after_write_file": result["after_write_file"],
                        "after_write_shmem": result["after_write_shmem"],
                        "after_read_current": result["after_read_current"],
                        "after_read_file": result["after_read_file"],
                        "after_read_shmem": result["after_read_shmem"],
                        "post_cleanup_current": read_int(cg / "memory.current"),
                        "post_cleanup_file": read_memory_stat(cg, "file"),
                        "post_cleanup_shmem": read_memory_stat(cg, "shmem"),
                        "rss_max_kib": result["rss_max_kib"],
                        "aggregate_fnv": result["aggregate_fnv"],
                        "write_to_close_mib_s": f"{total_bytes / (result['write_ms'] / 1000.0) / (1024 * 1024):.3f}",
                        "peak_delta_mib": f"{(result['sampled_peak_current'] - result['baseline_current']) / (1024 * 1024):.3f}",
                    }
                    writer.writerow(row)
                    output.flush()
                    run_rows.append(row)
                    print(f"RUN {mode} round={round_number} rc=0 "
                          f"write_ms={result['write_ms']:.3f} "
                          f"sync_ms={result['sync_ms']:.3f} "
                          f"read_ms={result['read_ms']:.3f} "
                          f"peak_delta_mib={row['peak_delta_mib']} "
                          f"shmem_mib={result['after_write_shmem'] / 1048576:.3f}",
                          flush=True)
                finally:
                    if run_dir.exists():
                        shutil.rmtree(run_dir)

    capacity_rows = []
    with (args.results / "capacity.csv").open("w", newline="") as output:
        writer = csv.DictWriter(output, lineterminator="\n", fieldnames=CAPACITY_FIELDS)
        writer.writeheader()
        for target in ("disk", "tmpfs"):
            root = args.disk_root if target == "disk" else args.tmpfs_root
            run_dir = root / "capacity"
            if run_dir.exists():
                raise SystemExit(f"refusing to reuse existing directory: {run_dir}")
            run_dir.mkdir()
            free_before = shutil.disk_usage(run_dir).free
            try:
                result, stderr = execute(binary, run_dir, cg,
                                          args.capacity_files, args.file_mib,
                                          0, 0)
                expected_rc = 0 if target == "disk" else 3
                if result["exit_code"] != expected_rc:
                    raise RuntimeError(f"{target} capacity result {result}, stderr={stderr}")
                if target == "tmpfs" and result["errno"] != 28:
                    raise RuntimeError(f"expected ENOSPC, got {result}")
                observed_files, observed_bytes = observed_tree(run_dir)
                free_after_failure = shutil.disk_usage(run_dir).free
                completed = (result["failed_file"] if result["exit_code"] != 0
                             else args.capacity_files)
                print(f"CAPACITY {target} rc={result['exit_code']} "
                      f"errno={result['errno']} completed={completed} "
                      f"observed_files={observed_files} "
                      f"partial_bytes={result['partial_bytes']} "
                      f"free_after={free_after_failure}", flush=True)
                shutil.rmtree(run_dir)
                free_after_cleanup = shutil.disk_usage(root).free
                row = {
                    "target": target,
                    "files": args.capacity_files,
                    "file_mib": args.file_mib,
                    "rc": result["exit_code"],
                    "expected_rc": expected_rc,
                    "errno": result["errno"],
                    "error": result.get("error", ""),
                    "completed_files": (result["failed_file"]
                                        if result["exit_code"] != 0
                                        else args.capacity_files),
                    "failed_file": result["failed_file"],
                    "partial_bytes": result["partial_bytes"],
                    "bytes_written": result["bytes_written"],
                    "observed_files": observed_files,
                    "observed_bytes": observed_bytes,
                    "free_before_bytes": free_before,
                    "free_after_failure_bytes": free_after_failure,
                    "free_after_cleanup_bytes": free_after_cleanup,
                    "write_ms": f"{result['write_ms']:.3f}",
                    "after_write_current": result["after_write_current"],
                    "after_write_file": result["after_write_file"],
                    "after_write_shmem": result["after_write_shmem"],
                }
                writer.writerow(row)
                output.flush()
                capacity_rows.append(row)
            finally:
                if run_dir.exists():
                    shutil.rmtree(run_dir)

    summary_fields = [
        "mode", "rounds", "total_bytes", "write_ms_median", "write_ms_min",
        "write_ms_max", "sync_ms_median", "read_ms_median",
        "write_to_close_mib_s_median", "peak_delta_mib_median",
        "after_write_current_delta_mib_median", "after_write_shmem_mib_median",
        "after_write_file_mib_median", "rss_hwm_mib_median", "aggregate_fnv",
    ]
    with (args.results / "summary.csv").open("w", newline="") as output:
        writer = csv.DictWriter(output, lineterminator="\n", fieldnames=summary_fields)
        writer.writeheader()
        for mode, _, _ in MODES:
            rows = [row for row in run_rows if row["mode"] == mode]
            total_bytes = int(rows[0]["total_bytes"])
            aggregate = {row["aggregate_fnv"] for row in rows}
            if len(aggregate) != 1:
                raise RuntimeError(f"aggregate hash differs in {mode}")
            values = lambda key: [float(row[key]) for row in rows]
            after_current_delta = [
                (float(row["after_write_current"]) - float(row["baseline_current"])) / 1048576
                for row in rows
            ]
            row = {
                "mode": mode,
                "rounds": len(rows),
                "total_bytes": total_bytes,
                "write_ms_median": f"{statistics.median(values('write_ms')):.3f}",
                "write_ms_min": f"{min(values('write_ms')):.3f}",
                "write_ms_max": f"{max(values('write_ms')):.3f}",
                "sync_ms_median": f"{statistics.median(values('sync_ms')):.3f}",
                "read_ms_median": f"{statistics.median(values('read_ms')):.3f}",
                "write_to_close_mib_s_median": f"{statistics.median(values('write_to_close_mib_s')):.3f}",
                "peak_delta_mib_median": f"{statistics.median(values('peak_delta_mib')):.3f}",
                "after_write_current_delta_mib_median": f"{statistics.median(after_current_delta):.3f}",
                "after_write_shmem_mib_median": f"{statistics.median(values('after_write_shmem')) / 1048576:.3f}",
                "after_write_file_mib_median": f"{statistics.median(values('after_write_file')) / 1048576:.3f}",
                "rss_hwm_mib_median": f"{statistics.median(values('rss_max_kib')) / 1024:.3f}",
                "aggregate_fnv": rows[0]["aggregate_fnv"],
            }
            writer.writerow(row)
            print(f"SUMMARY {mode} write_median={row['write_ms_median']}ms "
                  f"range={row['write_ms_min']}-{row['write_ms_max']} "
                  f"peak_delta={row['peak_delta_mib_median']}MiB "
                  f"shmem={row['after_write_shmem_mib_median']}MiB", flush=True)

    manifest = {
        "experiment": "tmpfs-regression-artifact-io",
        "created_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "rounds": args.rounds,
        "files": args.files,
        "file_mib": args.file_mib,
        "total_bytes": total_bytes,
        "capacity_files": args.capacity_files,
        "chunk_kib": 64,
        "binary_sha256": sha256(binary),
        "runner_sha256": sha256(Path(__file__).resolve()),
        "disk_fstype": disk_type,
        "tmpfs_fstype": tmpfs_type,
        "cgroup_memory_max": read_int(cg / "memory.max"),
        "cgroup_memory_swap_max": read_int(cg / "memory.swap.max"),
        "modes": [mode for mode, _, _ in MODES],
    }
    (args.results / "manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
    print(f"MATRIX COMPLETE: {len(run_rows)} normal runs, {len(capacity_rows)} capacity runs")


if __name__ == "__main__":
    main()
