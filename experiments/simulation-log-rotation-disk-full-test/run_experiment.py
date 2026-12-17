#!/usr/bin/env python3
"""Run deterministic log-full scenarios inside a size-limited tmpfs."""

import argparse
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import shlex
import signal
import subprocess
import time

RECORD_SIZE = 256
EXPECTED_FS_BYTES = 8 * 1024 * 1024
SEQ_RE = re.compile(rb"(?:HEAD|EVENT|ASSERT) seq=(\d{6})")


def run_text(args):
    return subprocess.run(args, text=True, capture_output=True, check=False).stdout.strip()


def environment(log_dir):
    mount = None
    for line in Path("/proc/mounts").read_text().splitlines():
        fields = line.split()
        if len(fields) >= 4 and fields[1] == log_dir:
            mount = {"source": fields[0], "fstype": fields[2], "options": fields[3]}
            break
    if mount is None or mount["fstype"] != "tmpfs":
        raise RuntimeError(f"refusing to use non-tmpfs directory: {log_dir}")
    usage = shutil.disk_usage(log_dir)
    return {
        "captured_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "kernel": Path("/proc/sys/kernel/osrelease").read_text().strip(),
        "machine": os.uname().machine,
        "os": run_text(["bash", "-c", ". /etc/os-release; echo \"$PRETTY_NAME\""]),
        "gcc": run_text(["gcc", "--version"]).splitlines()[0],
        "python": run_text(["python3", "--version"]),
        "bash": run_text(["bash", "--version"]).splitlines()[0],
        "mount": mount,
        "df_bytes": {"total": usage.total, "used": usage.used, "free": usage.free},
    }


def reset_log_dir(log_dir):
    # The caller verifies that this exact path is a tmpfs mount.
    for entry in log_dir.iterdir():
        if entry.is_dir() and not entry.is_symlink():
            shutil.rmtree(entry)
        else:
            entry.unlink()


def disk(log_dir):
    usage = shutil.disk_usage(log_dir)
    return {"total": usage.total, "used": usage.used, "free": usage.free}


def fd_position(pid, fd):
    try:
        for line in Path(f"/proc/{pid}/fdinfo/{fd}").read_text().splitlines():
            if line.startswith("pos:"):
                return int(line.split()[1])
    except (FileNotFoundError, PermissionError, ProcessLookupError):
        pass
    return None


def extents(path):
    fd = os.open(path, os.O_RDONLY)
    result = []
    try:
        size = os.fstat(fd).st_size
        offset = 0
        while offset < size and len(result) < 16:
            try:
                data = os.lseek(fd, offset, os.SEEK_DATA)
            except OSError as exc:
                if exc.errno == 6:  # ENXIO: no more data regions
                    break
                raise
            try:
                hole = os.lseek(fd, data, os.SEEK_HOLE)
            except OSError:
                hole = size
            result.append({"data_start": data, "data_end": min(hole, size)})
            offset = hole
    finally:
        os.close(fd)
    return result


def inspect_file(path):
    data = path.read_bytes()
    matches = list(SEQ_RE.finditer(data))
    first_line = None
    last_line = None
    if matches:
        first_start = matches[0].start()
        last_start = matches[-1].start()
        first_line = data[first_start:data.find(b"\n", first_start) + 1].decode("ascii").strip()
        last_line = data[last_start:data.find(b"\n", last_start) + 1].decode("ascii").strip()
    stat = path.stat()
    return {
        "name": path.name,
        "size": stat.st_size,
        "allocated_bytes": stat.st_blocks * 512,
        "record_matches": len(matches),
        "first_seq": int(matches[0].group(1)) if matches else None,
        "last_seq": int(matches[-1].group(1)) if matches else None,
        "first_record_offset": matches[0].start() if matches else None,
        "last_record_offset": matches[-1].start() if matches else None,
        "first_line": first_line,
        "last_line": last_line,
        "sha256": hashlib.sha256(data).hexdigest(),
        "extents": extents(path),
    }


def inventory(log_dir):
    files = [inspect_file(path) for path in sorted(log_dir.iterdir()) if path.is_file()]
    return {"disk": disk(log_dir), "files": files}


def parse_key_values(text, prefix):
    result = {}
    for line in text.splitlines():
        if line.startswith(prefix):
            for key, value in re.findall(r"(\w+)=([^\s]+)", line):
                result[key] = value
    return result


def wait_for_ready(process, ready_path):
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if ready_path.exists():
            fields = dict(re.findall(r"(\w+)=(\d+)", ready_path.read_text()))
            return {"pid": int(fields["pid"]), "fd": int(fields["fd"])}
        if process.poll() is not None:
            raise RuntimeError(f"simulator exited before ready: {process.returncode}")
        time.sleep(0.002)
    raise TimeoutError(f"ready marker timeout: {ready_path}")


def run_sim(case, root, log_dir, sim_bin, records):
    case_dir = root / case["name"]
    case_dir.mkdir(parents=True)
    log_path = log_dir / "sim.log"
    control = case_dir / "control"
    start_marker = case_dir / "sim-started"
    args = [
        str(sim_bin), "--records", str(records), "--log", str(log_path),
        "--strategy", case["strategy"], "--on-error", case["on_error"],
        "--pause-at", "5000,24000", "--control-prefix", str(control),
        "--start-marker", str(start_marker), "--rate", "5000",
    ]
    if case.get("append"):
        args.append("--append")
    if case["strategy"] == "rotate":
        args += ["--rotate-bytes", str(1024 * 1024), "--keep", "3"]

    wrapper = (
        'printf "WRAPPER shell_pid=%s\\n" "$$"; '
        '"$@"; child_rc=$?; '
        'printf "WRAPPER child_rc=%d\\n" "$child_rc"; '
        'exit "$child_rc"'
    )
    stdout_path = case_dir / "stdout.log"
    stderr_path = case_dir / "stderr.log"
    snapshots = []
    with stdout_path.open("wb") as stdout, stderr_path.open("wb") as stderr:
        process = subprocess.Popen(
            ["bash", "-c", wrapper, "bash"] + args,
            stdout=stdout, stderr=stderr,
        )
        for seq in (5000, 24000):
            ready_path = Path(f"{control}.ready.{seq}")
            child = wait_for_ready(process, ready_path)
            item = {"seq": seq, "child_pid": child["pid"]}
            item["before"] = {
                "fd_pos": fd_position(child["pid"], child["fd"]),
                "stat_size": log_path.stat().st_size if log_path.exists() else None,
                "disk": disk(log_dir),
            }
            if seq == 5000 and case["strategy"] == "rotate":
                item["early_inventory"] = inventory(log_dir)
            if seq == 24000 and case["strategy"].startswith("truncate"):
                os.truncate(log_path, 0)
                item["truncate_called"] = True
                item["after_truncate"] = {
                    "fd_pos": fd_position(child["pid"], child["fd"]),
                    "stat_size": log_path.stat().st_size,
                    "disk": disk(log_dir),
                }
            else:
                item["truncate_called"] = False
            snapshots.append(item)
            Path(f"{control}.continue.{seq}").write_text("continue\n")
        rc = process.wait(timeout=60)

    stdout_text = stdout_path.read_text()
    stderr_text = stderr_path.read_text()
    (case_dir / "snapshots.json").write_text(json.dumps(snapshots, indent=2) + "\n")
    final = inventory(log_dir)
    (case_dir / "inventory-final.json").write_text(json.dumps(final, indent=2) + "\n")
    result = parse_key_values(stdout_text, "SIM_RESULT ")
    shell_match = re.search(r"WRAPPER child_rc=(\d+)", stdout_text)
    shell_child = {"child_rc": shell_match.group(1)} if shell_match else {}
    cleanup_disk = None
    reset_log_dir(log_dir)
    cleanup_disk = disk(log_dir)

    return {
        "name": case["name"],
        "strategy": case["strategy"],
        "on_error": case["on_error"],
        "append": bool(case.get("append")),
        "runner_rc": rc,
        "shell_child_rc": int(shell_child.get("child_rc")) if shell_child else None,
        "sim_exit": int(parse_key_values(stdout_text, "SIM_EXIT ").get("code", -1)),
        "sim_complete": "SIM_COMPLETE" in stdout_text,
        "result": result,
        "first_write_error": next(
            (line for line in stderr_text.splitlines() if line.startswith("SIM_WRITE_ERROR")),
            None,
        ),
        "snapshots": snapshots,
        "final": final,
        "post_cleanup_disk": cleanup_disk,
        "start_marker": start_marker.exists(),
        "stdout": "stdout.log",
        "stderr": "stderr.log",
    }


def redirect_open_test(root, log_dir, sim_bin, records):
    case_dir = root / "redirect-open"
    case_dir.mkdir()
    reset_log_dir(log_dir)
    created = 0
    failure = None
    for index in range(128):
        try:
            (log_dir / f"inode-{index:03d}").touch()
            created += 1
        except OSError as exc:
            failure = {"errno": exc.errno, "strerror": exc.strerror}
            break
    start_marker = case_dir / "sim-started"
    stdout_path = case_dir / "stdout.log"
    stderr_path = case_dir / "stderr.log"
    sim_cmd = shlex.join([
        str(sim_bin), "--records", str(records), "--log", str(log_dir / "should-not-start.log"),
        "--start-marker", str(start_marker),
    ])
    redirect_path = log_dir / "redirect-new.out"
    with stdout_path.open("wb") as stdout, stderr_path.open("wb") as stderr:
        rc = subprocess.run(
            ["bash", "-c", f"{sim_cmd} > {shlex.quote(str(redirect_path))}"],
            stdout=stdout, stderr=stderr, check=False,
        ).returncode
    text = stderr_path.read_text()
    reset_log_dir(log_dir)
    return {
        "name": "redirect-open", "filler_files_created": created,
        "create_failure": failure, "shell_rc": rc,
        "sim_started": start_marker.exists(),
        "stderr": text.strip(), "post_cleanup_disk": disk(log_dir),
    }


def consume_blocks(log_dir):
    filler = log_dir / "block-filler"
    fd = os.open(filler, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
    failure = None
    try:
        for size in (1024 * 1024, 4096, 1):
            data = b"F" * size
            while True:
                try:
                    written = os.write(fd, data)
                except OSError as exc:
                    if exc.errno != 28:
                        raise
                    failure = {"errno": exc.errno, "strerror": exc.strerror,
                               "last_chunk_bytes": size}
                    break
                if written == 0:
                    failure = {"errno": 28, "strerror": "short write returned 0",
                               "last_chunk_bytes": size}
                    break
            if size == 1 and failure:
                break
            failure = None
    finally:
        os.close(fd)
    return failure


def redirect_write_test(root, log_dir):
    case_dir = root / "redirect-write"
    case_dir.mkdir()
    reset_log_dir(log_dir)
    output = log_dir / "shell.stdout"
    output.touch()
    failure = consume_blocks(log_dir)
    stderr_path = case_dir / "stderr.log"
    stdout_path = case_dir / "stdout.log"
    with stdout_path.open("wb") as stdout, stderr_path.open("wb") as stderr:
        rc = subprocess.run(
            ["bash", "-c", f"printf 'REDIRECT_WRITE_PAYLOAD\\n' > {shlex.quote(str(output))}"],
            stdout=stdout, stderr=stderr, check=False,
        ).returncode
    result = {
        "name": "redirect-write", "fill_failure": failure, "shell_rc": rc,
        "output_size": output.stat().st_size, "stderr": stderr_path.read_text().strip(),
        "disk_before_cleanup": disk(log_dir),
    }
    reset_log_dir(log_dir)
    result["post_cleanup_disk"] = disk(log_dir)
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", required=True, type=Path)
    parser.add_argument("--log-dir", default=Path("/log"), type=Path)
    parser.add_argument("--records", default=50000, type=int)
    parser.add_argument("--sim", default=Path("/work/sim_log"), type=Path)
    args = parser.parse_args()

    env = environment(str(args.log_dir))
    if env["df_bytes"]["total"] != EXPECTED_FS_BYTES:
        raise RuntimeError(f"expected 8MiB tmpfs, got {env['df_bytes']['total']}")
    args.results.mkdir(parents=True, exist_ok=True)
    if any(args.results.iterdir()):
        raise RuntimeError(f"results directory must be empty: {args.results}")
    (args.results / "environment.json").write_text(json.dumps(env, indent=2) + "\n")

    cases = [
        {"name": "none-fatal", "strategy": "none", "on_error": "fatal"},
        {"name": "none-ignore", "strategy": "none", "on_error": "ignore"},
        {"name": "rotate", "strategy": "rotate", "on_error": "fatal"},
        {"name": "truncate-append", "strategy": "truncate", "on_error": "fatal", "append": True},
        {"name": "truncate-offset", "strategy": "truncate", "on_error": "fatal", "append": False},
    ]
    results = []
    for case in cases:
        print(f"RUN {case['name']}", flush=True)
        results.append(run_sim(case, args.results, args.log_dir, args.sim, args.records))
    print("RUN redirect-open", flush=True)
    results.append(redirect_open_test(args.results, args.log_dir, args.sim, args.records))
    print("RUN redirect-write", flush=True)
    results.append(redirect_write_test(args.results, args.log_dir))

    summary = {
        "record_size": RECORD_SIZE,
        "planned_records": args.records,
        "target_records_per_second": 5000,
        "record_interval_ns": 200000,
        "pause_seq": [5000, 24000],
        "rotation": {"bytes": 1048576, "keep": 3, "max_own_log_bytes": 4 * 1048576},
        "results": results,
    }
    (args.results / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(f"WROTE {args.results / 'summary.json'}")


if __name__ == "__main__":
    main()
