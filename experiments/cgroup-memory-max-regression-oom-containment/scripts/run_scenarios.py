#!/usr/bin/env python3
import argparse
import csv
import hashlib
import json
import os
from pathlib import Path
import select
import statistics
import subprocess
import time

FIELDS = [
    "scenario", "round", "cgroup_scope", "normal_limit_mib", "leak_limit_mib",
    "normal_rc", "leak_rc", "normal_completed", "normal_elapsed_ms",
    "leak_elapsed_ms", "leak_last_mib", "normal_rss_hwm_kib",
    "normal_before_current", "normal_after_current", "normal_peak",
    "normal_oom_delta", "normal_oom_kill_delta",
    "leak_before_current", "leak_after_current", "leak_peak",
    "leak_oom_delta", "leak_oom_kill_delta",
    "normal_container_running", "normal_docker_oom_killed",
    "leak_container_running", "leak_docker_oom_killed",
]


def run(args, check=True):
    result = subprocess.run(args, text=True, capture_output=True)
    if check and result.returncode:
        raise RuntimeError(f"command failed ({result.returncode}): {' '.join(args)}\n{result.stderr}")
    return result


def exec_output(name, command):
    result = run(["docker", "exec", name] + command)
    return result.stdout.strip()


def read_events(name):
    text = exec_output(name, ["cat", "/sys/fs/cgroup/memory.events"])
    events = {}
    for line in text.splitlines():
        key, value = line.split()
        events[key] = int(value)
    return events


def read_number(name, key):
    return int(exec_output(name, ["cat", f"/sys/fs/cgroup/{key}"]))


def inspect(name):
    text = run(["docker", "inspect", "-f",
                "{{.State.Running}} {{.State.OOMKilled}}", name]).stdout.split()
    return {"running": text[0] == "true", "docker_oom_killed": text[1] == "true"}


def last_json_event(stdout, event):
    found = {}
    for line in stdout.splitlines():
        try:
            item = json.loads(line)
        except json.JSONDecodeError:
            continue
        if item.get("event") == event:
            found = item
        elif event == "allocated" and item.get("event") == "allocated":
            found = item
    return found


def start_test(name, mode, normal_mib, hold_ms):
    args = ["docker", "exec", name, "/opt/cgroup-test/memory_tests",
            "--mode", mode, "--mib", str(normal_mib), "--hold-ms", str(hold_ms)]
    started = time.monotonic()
    process = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                text=True, bufsize=1)
    return process, started


def wait_ready(process):
    ready, _, _ = select.select([process.stdout], [], [], 15)
    if not ready:
        process.kill()
        raise RuntimeError("normal test did not become ready")
    line = process.stdout.readline()
    if not line:
        stderr = process.stderr.read()
        raise RuntimeError(f"normal test exited before ready: {stderr}")
    return json.loads(line)


def stop_containers(names):
    for name in names:
        subprocess.run(["docker", "rm", "-f", name], check=False,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", required=True, type=Path)
    parser.add_argument("--image", default="gcc:13")
    parser.add_argument("--rounds", type=int, default=3)
    parser.add_argument("--normal-mib", type=int, default=24)
    parser.add_argument("--hold-ms", type=int, default=2500)
    args = parser.parse_args()

    if args.results.exists() and any(args.results.iterdir()):
        raise SystemExit(f"results directory is not empty: {args.results}")
    args.results.mkdir(parents=True, exist_ok=True)

    repo = Path(__file__).resolve().parents[1]
    build = repo / "build"
    build.mkdir(exist_ok=True)
    binary = build / "memory_tests"
    run(["docker", "run", "--rm", "-v", f"{repo}:/work", "-w", "/work",
         args.image, "g++", "-O2", "-std=c++17", "-Wall", "-Wextra",
         "-pedantic", "src/memory_tests.cpp", "-o", "build/memory_tests"])
    binary_sha256 = hashlib.sha256(binary.read_bytes()).hexdigest()

    scenarios = {
        "shared96": {"normal": 96, "leak": 96, "shared": True},
        "shared192": {"normal": 192, "leak": 192, "shared": True},
        "isolated48": {"normal": 48, "leak": 48, "shared": False},
    }
    rows = []
    raw = []
    for scenario, spec in scenarios.items():
        for round_number in range(1, args.rounds + 1):
            suffix = f"{os.getpid()}-{scenario}-{round_number}"
            normal_name = f"cgroup-normal-{suffix}"
            leak_name = f"cgroup-leak-{suffix}" if not spec["shared"] else normal_name
            names = [normal_name] if spec["shared"] else [normal_name, leak_name]
            created = []
            try:
                targets = [(normal_name, spec["normal"])]
                if not spec["shared"]:
                    targets.append((leak_name, spec["leak"]))
                for name, limit in targets:
                    run(["docker", "run", "-d", "--name", name,
                         "--memory", f"{limit}m", "--memory-swap", f"{limit}m",
                         "--cgroupns=private", args.image, "sleep", "600"])
                    created.append(name)
                    exec_output(name, ["mkdir", "-p", "/opt/cgroup-test"])
                    run(["docker", "cp", str(binary), f"{name}:/opt/cgroup-test/memory_tests"])

                before = {
                    "normal": read_events(normal_name),
                    "leak": read_events(leak_name),
                }
                before_current = {
                    "normal": read_number(normal_name, "memory.current"),
                    "leak": read_number(leak_name, "memory.current"),
                }
                normal_process, normal_started = start_test(
                    normal_name, "normal", args.normal_mib, args.hold_ms)
                ready = wait_ready(normal_process)
                leak_process, leak_started = start_test(
                    leak_name, "leak", args.normal_mib, args.hold_ms)
                leak_stdout, leak_stderr = leak_process.communicate(timeout=30)
                leak_elapsed = round((time.monotonic() - leak_started) * 1000, 1)
                normal_stdout, normal_stderr = normal_process.communicate(timeout=30)
                normal_elapsed = round((time.monotonic() - normal_started) * 1000, 1)

                after = {
                    "normal": read_events(normal_name),
                    "leak": read_events(leak_name),
                }
                metrics = {}
                for role, name in (("normal", normal_name), ("leak", leak_name)):
                    metrics[role] = {
                        "current": read_number(name, "memory.current"),
                        "peak": read_number(name, "memory.peak"),
                        "inspect": inspect(name),
                    }
                normal_done = last_json_event(normal_stdout, "done")
                leak_last = last_json_event(leak_stdout, "allocated")
                row = {
                    "scenario": scenario,
                    "round": round_number,
                    "cgroup_scope": "shared" if spec["shared"] else "isolated",
                    "normal_limit_mib": spec["normal"],
                    "leak_limit_mib": spec["leak"],
                    "normal_rc": normal_process.returncode,
                    "leak_rc": leak_process.returncode,
                    "normal_completed": int(bool(normal_done)),
                    "normal_elapsed_ms": normal_elapsed,
                    "leak_elapsed_ms": leak_elapsed,
                    "leak_last_mib": leak_last.get("allocated_mib", ""),
                    "normal_rss_hwm_kib": normal_done.get("rss_hwm_kib", ready.get("rss_hwm_kib", "")),
                    "normal_before_current": before_current["normal"],
                    "normal_after_current": metrics["normal"]["current"],
                    "normal_peak": metrics["normal"]["peak"],
                    "normal_oom_delta": after["normal"].get("oom", 0) - before["normal"].get("oom", 0),
                    "normal_oom_kill_delta": after["normal"].get("oom_kill", 0) - before["normal"].get("oom_kill", 0),
                    "leak_before_current": before_current["leak"],
                    "leak_after_current": metrics["leak"]["current"],
                    "leak_peak": metrics["leak"]["peak"],
                    "leak_oom_delta": after["leak"].get("oom", 0) - before["leak"].get("oom", 0),
                    "leak_oom_kill_delta": after["leak"].get("oom_kill", 0) - before["leak"].get("oom_kill", 0),
                    "normal_container_running": int(metrics["normal"]["inspect"]["running"]),
                    "normal_docker_oom_killed": int(metrics["normal"]["inspect"]["docker_oom_killed"]),
                    "leak_container_running": int(metrics["leak"]["inspect"]["running"]),
                    "leak_docker_oom_killed": int(metrics["leak"]["inspect"]["docker_oom_killed"]),
                }
                rows.append(row)
                raw.append({
                    "row": row,
                    "ready": ready,
                    "normal_stdout": normal_stdout,
                    "normal_stderr": normal_stderr,
                    "leak_stdout": leak_stdout,
                    "leak_stderr": leak_stderr,
                    "before_events": before,
                    "after_events": after,
                })
                print(f"SCENARIO {scenario} round={round_number} normal_rc={row['normal_rc']} "
                      f"leak_rc={row['leak_rc']} last={row['leak_last_mib']}MiB "
                      f"normal_oom_kill=+{row['normal_oom_kill_delta']} "
                      f"leak_oom_kill=+{row['leak_oom_kill_delta']}", flush=True)
            finally:
                stop_containers(created)

    with (args.results / "runs.csv").open("w", newline="") as output:
        writer = csv.DictWriter(output, fieldnames=FIELDS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    (args.results / "raw.json").write_text(
        json.dumps(raw, indent=2, ensure_ascii=False) + "\n")

    summary = []
    for scenario in scenarios:
        group = [row for row in rows if row["scenario"] == scenario]
        item = {"scenario": scenario, "runs": len(group)}
        for key in ("normal_rc", "leak_rc", "normal_completed", "leak_last_mib",
                    "leak_elapsed_ms", "normal_oom_kill_delta", "leak_oom_kill_delta",
                    "normal_peak", "leak_peak"):
            values = [float(row[key]) for row in group if row[key] != ""]
            item[f"{key}_median"] = round(statistics.median(values), 3) if values else ""
        summary.append(item)
    with (args.results / "summary.csv").open("w", newline="") as output:
        fields = list(summary[0])
        writer = csv.DictWriter(output, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(summary)

    (args.results / "manifest.json").write_text(json.dumps({
        "created_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "image": args.image,
        "rounds": args.rounds,
        "normal_mib": args.normal_mib,
        "hold_ms": args.hold_ms,
        "binary_sha256": binary_sha256,
        "design": {
            "shared96": "normal and leak processes in one 96MiB container cgroup",
            "shared192": "normal and leak processes in one 192MiB container cgroup",
            "isolated48": "normal and leak in separate 48MiB container cgroups",
        },
        "boundary": "Docker creates the cgroups; no nested cgroup or host cgroup was modified.",
    }, indent=2, ensure_ascii=False) + "\n")
    print(f"SCENARIOS COMPLETE: {len(rows)} rounds")


if __name__ == "__main__":
    main()
