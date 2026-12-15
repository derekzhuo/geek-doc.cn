#!/usr/bin/env python3
import argparse
import csv
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time


def run(args, check=True, capture=True):
    return subprocess.run(args, check=check, text=True,
                          capture_output=capture)


def docker_exec(name, command, check=True):
    result = run(["docker", "exec", name] + command, check=check)
    return result.stdout.strip()


def read_cgroup(name, file_name):
    return int(docker_exec(name, ["cat", f"/sys/fs/cgroup/{file_name}"]))


def read_events(name):
    text = docker_exec(name, ["cat", "/sys/fs/cgroup/memory.events"])
    events = {}
    for line in text.splitlines():
        key, value = line.split()
        events[key] = int(value)
    return events


def parse_json(text):
    lines = [line for line in text.splitlines() if line.strip()]
    return json.loads(lines[-1]) if lines else {}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", required=True, type=Path)
    parser.add_argument("--image", required=True,
                        help="Linux image containing g++, e.g. gcc:13")
    parser.add_argument("--rounds", type=int, default=3)
    parser.add_argument("--memory", default="96m")
    parser.add_argument("--hog-mib", type=int, default=72)
    args = parser.parse_args()

    if args.results.exists() and any(args.results.iterdir()):
        raise SystemExit(f"results directory is not empty: {args.results}")
    args.results.mkdir(parents=True, exist_ok=True)
    repo = Path(__file__).resolve().parents[1]
    build_dir = repo / "build"
    build_dir.mkdir(exist_ok=True)
    binaries = {}
    for source_name, binary_name in (("artifact_writer.cpp", "artifact_writer"),
                                      ("memory_hog.cpp", "memory_hog")):
        output = build_dir / binary_name
        run(["docker", "run", "--rm", "-v", f"{repo}:/work", "-w", "/work",
             args.image, "g++", "-O2", "-std=c++17", "-Wall", "-Wextra",
             "-pedantic", f"src/{source_name}", "-o", f"build/{binary_name}"])
        binaries[binary_name] = hashlib.sha256(output.read_bytes()).hexdigest()
    rows = []
    raw = []
    fields = [
        "target", "round", "memory_limit", "hog_mib", "writer_rc",
        "writer_write_ms", "writer_after_write_current", "before_current",
        "before_max_events", "before_oom_kill_events", "hog_rc",
        "hog_memory_current", "hog_rss_hwm_kib", "after_current",
        "after_peak", "after_max_events", "after_oom_events",
        "after_oom_kill_events", "artifacts", "container_running",
        "docker_oom_killed",
    ]

    for target in ("disk", "tmpfs"):
        for round_number in range(1, args.rounds + 1):
            name = f"tmpfs-artifact-pressure-{os.getpid()}-{target}-{round_number}"
            root = "/tmp/pressure-artifacts" if target == "disk" else "/dev/shm/pressure-artifacts"
            created = False
            try:
                run(["docker", "run", "-d", "--name", name,
                     "--memory", args.memory, "--memory-swap", args.memory,
                     "--cgroupns=private", args.image, "sleep", "600"])
                created = True
                docker_exec(name, ["mkdir", "-p", "/opt/pressure", root])
                for binary_name in ("artifact_writer", "memory_hog"):
                    run(["docker", "cp", str(build_dir / binary_name),
                         f"{name}:/opt/pressure/{binary_name}"])

                writer = parse_json(docker_exec(name, [
                    "/opt/pressure/artifact_writer", "--dir", root,
                    "--files", "32", "--mib", "1", "--sync", "0", "--read", "0",
                ]))
                before_current = read_cgroup(name, "memory.current")
                before_events = read_events(name)
                hog = run(["docker", "exec", name, "/opt/pressure/memory_hog",
                           "--mib", str(args.hog_mib), "--hold-ms", "1000"],
                          check=False)
                hog_json = parse_json(hog.stdout)
                after_current = read_cgroup(name, "memory.current")
                after_peak = read_cgroup(name, "memory.peak")
                after_events = read_events(name)
                artifacts = len([line for line in docker_exec(
                    name, ["find", root, "-maxdepth", "1", "-type", "f"]
                ).splitlines() if line])
                inspect = subprocess.run(
                    ["docker", "inspect", "-f",
                     "{{.State.Running}} {{.State.OOMKilled}}", name],
                    check=True, text=True, capture_output=True).stdout.split()
                row = {
                    "target": target,
                    "round": round_number,
                    "memory_limit": args.memory,
                    "hog_mib": args.hog_mib,
                    "writer_rc": writer["exit_code"],
                    "writer_write_ms": f"{writer['write_ms']:.3f}",
                    "writer_after_write_current": writer["after_write_current"],
                    "before_current": before_current,
                    "before_max_events": before_events.get("max", -1),
                    "before_oom_kill_events": before_events.get("oom_kill", -1),
                    "hog_rc": hog.returncode,
                    "hog_memory_current": hog_json.get("memory_current", ""),
                    "hog_rss_hwm_kib": hog_json.get("rss_hwm_kib", ""),
                    "after_current": after_current,
                    "after_peak": after_peak,
                    "after_max_events": after_events.get("max", -1),
                    "after_oom_events": after_events.get("oom", -1),
                    "after_oom_kill_events": after_events.get("oom_kill", -1),
                    "artifacts": artifacts,
                    "container_running": inspect[0],
                    "docker_oom_killed": inspect[1],
                }
                rows.append(row)
                raw.append({"row": row, "writer": writer,
                            "hog_stdout": hog.stdout, "hog_stderr": hog.stderr,
                            "before_events": before_events,
                            "after_events": after_events})
                print(f"PRESSURE {target} round={round_number} "
                      f"writer_rc={writer['exit_code']} hog_rc={hog.returncode} "
                      f"max={after_events.get('max')} "
                      f"oom_kill={after_events.get('oom_kill')} "
                      f"after_current={after_current} artifacts={artifacts}",
                      flush=True)
            finally:
                if created:
                    subprocess.run(["docker", "rm", "-f", name], check=False,
                                   stdout=subprocess.DEVNULL,
                                   stderr=subprocess.DEVNULL)

    with (args.results / "pressure.csv").open("w", newline="") as output:
        writer = csv.DictWriter(output, lineterminator="\n", fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)
    (args.results / "pressure-raw.json").write_text(
        json.dumps(raw, indent=2, ensure_ascii=False) + "\n")
    (args.results / "pressure-manifest.json").write_text(json.dumps({
        "created_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "image": args.image,
        "rounds": args.rounds,
        "memory_limit": args.memory,
        "memory_swap": args.memory,
        "hog_mib": args.hog_mib,
        "binary_sha256": binaries,
        "artifact_files": 32,
        "artifact_mib": 1,
        "note": "Each round used a fresh container and private cgroup namespace.",
    }, indent=2) + "\n")
    print(f"PRESSURE COMPLETE: {len(rows)} rounds")


if __name__ == "__main__":
    main()
