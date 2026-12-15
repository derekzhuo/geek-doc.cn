#!/usr/bin/env python3
"""Measure Verilator generation, GCC compilation/link and simulation RSS.

All measurements are local process measurements. Build parallelism is fixed
at one, and compiler subprograms are probed directly through COMPILER_PATH.
"""
import argparse
import csv
import datetime as dt
import hashlib
import json
import os
import re
import resource
import shlex
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

FIELDS = [
    "n", "round", "cycles", "input_add", "signature",
    "gen_peak_kb", "compile_peak_kb", "link_peak_kb", "runtime_peak_kb",
    "gen_wall_s", "compile_wall_s", "link_wall_s", "runtime_wall_s",
    "root_bytes", "top_bytes", "rss_before_kb", "rss_after_ctor_kb",
    "rss_final_kb", "self_peak_kb", "generated_cpp_bytes",
    "generated_cpp_lines", "root_header_bytes", "array_fields",
    "lane_indices", "state0_mentions", "state1_mentions",
]


def now_utc():
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()


def tool_version(argv):
    try:
        return subprocess.check_output(argv, text=True, stderr=subprocess.STDOUT).strip()
    except (OSError, subprocess.CalledProcessError) as exc:
        return f"unavailable: {exc}"


def run_child(argv, cwd, log_path, env, display=None):
    """Run a direct child and return wait4 peak RSS in KiB."""
    display = display or argv
    fd = os.open(log_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
    header = "$ " + shlex.join(str(x) for x in display) + "\n"
    os.write(fd, header.encode("utf-8", "replace"))
    pid = os.fork()
    if pid == 0:
        try:
            os.dup2(fd, 1)
            os.dup2(fd, 2)
            os.close(fd)
            os.chdir(cwd)
            os.execvpe(argv[0], argv, env)
        except OSError as exc:
            print(f"exec failed: {exc}", file=sys.stderr)
            os._exit(127)
    os.close(fd)
    started = time.monotonic()
    while True:
        try:
            _, status, usage = os.wait4(pid, 0)
            break
        except InterruptedError:
            continue
    wall_s = time.monotonic() - started
    if os.WIFEXITED(status):
        rc = os.WEXITSTATUS(status)
    elif os.WIFSIGNALED(status):
        rc = 128 + os.WTERMSIG(status)
    else:
        rc = 1
    return rc, usage.ru_maxrss, wall_s


def parse_runtime(log_text):
    result = {}
    patterns = {
        "root_bytes": r"MODEL lanes=\d+ top_bytes=(\d+) root_bytes=(\d+)",
        "rss_before_kb": r"RSS_POINT before_ctor_kb=(-?\d+) after_ctor_kb=(-?\d+) final_kb=(-?\d+)",
        "signature": r"RUN lanes=\d+ cycles=\d+ input_add=\d+ signature=([0-9a-f]+) self_peak_kb=(-?\d+)",
        "launcher": r"LAUNCHER_WAIT4 exit=(\d+) peak_kb=(\d+) wall_s=([0-9.]+)",
    }
    match = re.search(patterns["root_bytes"], log_text)
    if not match:
        raise RuntimeError("MODEL line missing")
    result["top_bytes"] = int(match.group(1))
    result["root_bytes"] = int(match.group(2))
    match = re.search(patterns["rss_before_kb"], log_text)
    if not match:
        raise RuntimeError("RSS_POINT line missing")
    result["rss_before_kb"] = int(match.group(1))
    result["rss_after_ctor_kb"] = int(match.group(2))
    result["rss_final_kb"] = int(match.group(3))
    match = re.search(patterns["signature"], log_text)
    if not match:
        raise RuntimeError("RUN line missing")
    result["signature"] = match.group(1)
    result["self_peak_kb"] = int(match.group(2))
    match = re.search(patterns["launcher"], log_text)
    if not match:
        raise RuntimeError("LAUNCHER_WAIT4 line missing")
    result["launcher_exit"] = int(match.group(1))
    result["launcher_peak_kb"] = int(match.group(2))
    result["launcher_wall_s"] = float(match.group(3))
    return result


def generated_metrics(obj_dir):
    cpp_bytes = 0
    cpp_lines = 0
    for path in obj_dir.iterdir():
        if path.is_file() and path.suffix in {".cpp", ".h"}:
            data = path.read_bytes()
            cpp_bytes += len(data)
            cpp_lines += data.count(b"\n")
    root_h = obj_dir / "Vrss_top___024root.h"
    if not root_h.exists():
        raise RuntimeError(f"generated root header missing: {root_h}")
    text = root_h.read_text(encoding="utf-8", errors="replace")
    array_fields = len(re.findall(r"VlUnpacked<[^;]+>\s+\w+\s*;", text))
    lane_index_values = [
        int(value) for value in re.findall(r"g_lane__BRA__(\d+)__KET", text)
    ]
    lane_indices = len(set(lane_index_values))
    state0_mentions = text.count("state0")
    state1_mentions = text.count("state1")
    selected = [
        line.strip() for line in text.splitlines()
        if any(key in line for key in ("state0", "state1", "acc", "tag"))
    ]
    array_declarations = [line.strip() for line in text.splitlines() if "VlUnpacked<" in line]
    evidence_lines = (
        selected[:16]
        + ["...", f"... {max(0, len(selected) - 32)} selected lines omitted ...", "..."]
        + selected[-16:]
        + array_declarations
    )
    return {
        "generated_cpp_bytes": cpp_bytes,
        "generated_cpp_lines": cpp_lines,
        "root_header_bytes": root_h.stat().st_size,
        "array_fields": array_fields,
        "lane_indices": lane_indices,
        "state0_mentions": state0_mentions,
        "state1_mentions": state1_mentions,
        "root_evidence": "\n".join(evidence_lines),
    }


def append_csv(path, fieldnames, row):
    new_file = not path.exists() or path.stat().st_size == 0
    with path.open("a", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames)
        if new_file:
            writer.writeheader()
        writer.writerow(row)


def median_int(values):
    value = statistics.median(values)
    return str(int(value)) if float(value).is_integer() else f"{value:.1f}"


def write_summary(out_dir):
    with (out_dir / "runs.csv").open(newline="", encoding="utf-8") as handle:
        rows = list(csv.DictReader(handle))
    groups = {}
    for row in rows:
        groups.setdefault(int(row["n"]), []).append(row)
    fields = [
        "n", "rounds", "cycles", "signatures", "gen_peak_median_kb",
        "compile_peak_median_kb", "link_peak_median_kb",
        "runtime_peak_median_kb", "runtime_wall_median_s",
        "root_bytes", "generated_cpp_bytes", "array_fields",
    ]
    with (out_dir / "summary.csv").open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields)
        writer.writeheader()
        for n in sorted(groups):
            group = groups[n]
            writer.writerow({
                "n": n,
                "rounds": len(group),
                "cycles": group[0]["cycles"],
                "signatures": "|".join(sorted({r["signature"] for r in group})),
                "gen_peak_median_kb": median_int([int(r["gen_peak_kb"]) for r in group]),
                "compile_peak_median_kb": median_int([int(r["compile_peak_kb"]) for r in group]),
                "link_peak_median_kb": median_int([int(r["link_peak_kb"]) for r in group]),
                "runtime_peak_median_kb": median_int([int(r["runtime_peak_kb"]) for r in group]),
                "runtime_wall_median_s": f"{statistics.median(float(r['runtime_wall_s']) for r in group):.6f}",
                "root_bytes": group[0]["root_bytes"],
                "generated_cpp_bytes": group[0]["generated_cpp_bytes"],
                "array_fields": group[0]["array_fields"],
            })


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--sizes", default="1,4,16,64")
    parser.add_argument("--rounds", type=int, default=3)
    parser.add_argument("--cycles", type=int, default=100000)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--work-parent", type=Path, default=Path("/tmp"))
    parser.add_argument("--keep-work", action="store_true")
    args = parser.parse_args()

    if args.out.exists() and any(args.out.iterdir()):
        parser.error(f"output directory is not empty: {args.out}")
    sizes = [int(x) for x in args.sizes.split(",") if x]
    if not sizes or any(n < 1 for n in sizes):
        parser.error("sizes must be positive integers")
    if args.rounds < 1 or args.cycles < 1:
        parser.error("rounds and cycles must be positive")

    package = Path(__file__).resolve().parent.parent
    args.out.mkdir(parents=True, exist_ok=True)
    logs_out = args.out / "logs"
    logs_out.mkdir()
    work_root = Path(tempfile.mkdtemp(prefix="verilator-rss-", dir=args.work_parent))

    env = os.environ.copy()
    env.update({"LC_ALL": "C", "CCACHE_DISABLE": "1", "TZ": "UTC"})
    verilator = shutil.which("verilator_bin") or shutil.which("verilator")
    if not verilator:
        parser.error("Verilator not found")
    gxx = shutil.which("g++") or shutil.which("c++")
    if not gxx:
        parser.error("g++ not found")
    cc = shutil.which("cc") or gxx
    launcher = work_root / "rss_launcher"
    subprocess.run([
        cc, "-std=c11", "-O2", "-Wall", "-Wextra",
        str(package / "scripts" / "rss_launcher.c"), "-o", str(launcher),
    ], check=True)

    real_tools = {
        "cc1plus": subprocess.check_output([gxx, "-print-prog-name=cc1plus"], text=True).strip(),
        "collect2": subprocess.check_output([gxx, "-print-prog-name=collect2"], text=True).strip(),
        "ld": shutil.which("ld") or subprocess.check_output([gxx, "-print-prog-name=ld"], text=True).strip(),
        "as": shutil.which("as") or subprocess.check_output([gxx, "-print-prog-name=as"], text=True).strip(),
    }
    for name, path in list(real_tools.items()):
        if not os.path.isabs(path):
            real_tools[name] = shutil.which(path) or path

    env_lines = [
        f"captured_utc={now_utc()}",
        f"verilator={tool_version([verilator, '--version'])}",
        f"compiler={tool_version([gxx, '--version']).splitlines()[0]}",
        f"python={sys.version.split()[0]}",
        f"platform={sys.platform}",
        f"cpu_count={os.cpu_count()}",
        f"verilator_path={Path(verilator).name}",
        "build_jobs=1",
        "optimization=Verilator -O2; generated Makefile default OPT_FAST (observed C++ -Os in build.log)",
        f"cycles={args.cycles}",
        f"sizes={','.join(map(str, sizes))}",
        f"rounds={args.rounds}",
        "stimulus=scalar formula in C++; no stimulus file",
        "waveform=disabled",
        "rss_unit=KiB; wait4 ru_maxrss for direct child",
        "runtime_parent=small C launcher execed before fork; reports direct sim child",
        "runtime_wall=launcher monotonic clock from before fork through wait4",
        "build_peak=max cc1plus/as (compile) or collect2/ld (link), not make/g++",
        f"real_cc1plus={real_tools['cc1plus']}",
        f"real_collect2={real_tools['collect2']}",
        f"real_ld={real_tools['ld']}",
        f"real_as={real_tools['as']}",
    ]
    meminfo = Path("/proc/meminfo")
    if meminfo.exists():
        for line in meminfo.read_text().splitlines():
            if line.startswith("MemTotal:"):
                env_lines.append(line.replace(" ", "").replace("MemTotal:", "mem_total="))
                break
    cgroup_max = Path("/sys/fs/cgroup/memory.max")
    if cgroup_max.exists():
        env_lines.append(f"cgroup_memory_max={cgroup_max.read_text().strip()}")
    cpu_max = Path("/sys/fs/cgroup/cpu.max")
    if cpu_max.exists():
        env_lines.append(f"cgroup_cpu_max={cpu_max.read_text().strip()}")
    (args.out / "environment.txt").write_text("\n".join(env_lines) + "\n", encoding="utf-8")
    manifest = {
        "captured_utc": now_utc(), "sizes": sizes, "rounds": args.rounds,
        "cycles": args.cycles, "input_add_main": 0, "input_add_control": 1,
        "verilator_flags": [
            "--cc", "--exe", "--O2", "--top-module", "rss_top",
            "-CFLAGS", "-DMODEL_LANES=<N>",
        ],
        "make_flags": ["-f", "Vrss_top.mk", "-j1", "CXX=g++"],
        "rss_unit": "KiB",
    }
    (args.out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    all_probes = []
    try:
        for n in sizes:
            for round_no in range(1, args.rounds + 1):
                print(f"== N={n} round={round_no} ==", flush=True)
                round_dir = work_root / f"n{n}-r{round_no}"
                round_dir.mkdir(parents=True)
                shutil.copytree(package / "rtl", round_dir / "rtl")
                shutil.copytree(package / "tb", round_dir / "tb")
                obj_dir = round_dir / "obj_dir"
                probe_csv = round_dir / "probes.csv"
                probe_bin = round_dir / "probe-bin"
                probe_bin.mkdir()
                for tool in real_tools:
                    (probe_bin / tool).symlink_to(package / "scripts" / "tool_probe.py")

                round_env = env.copy()
                round_env.update({
                    "COMPILER_PATH": str(probe_bin),
                    "PROBE_CSV": str(probe_csv),
                    "PROBE_N": str(n),
                    "PROBE_ROUND": str(round_no),
                    "REAL_CC1PLUS": real_tools["cc1plus"],
                    "REAL_COLLECT2": real_tools["collect2"],
                    "REAL_LD": real_tools["ld"],
                    "REAL_AS": real_tools["as"],
                })

                gen_log = round_dir / "generate.log"
                gen_argv = [
                    verilator, "--cc", "--exe", "--O2", "--Wno-fatal",
                    f"-GN_LANES={n}", "--top-module", "rss_top",
                    "-CFLAGS", f"-DMODEL_LANES={n}",
                    "--Mdir", "obj_dir", "rtl/rss_top.sv", "tb/sim_main.cpp",
                ]
                rc, gen_rss, gen_wall = run_child(gen_argv, round_dir, gen_log, round_env)
                if rc != 0:
                    raise RuntimeError(f"Verilator failed N={n} r={round_no}, rc={rc}, log={gen_log}")

                metrics = generated_metrics(obj_dir)
                make_log = round_dir / "build.log"
                rc, _make_rss, _make_wall = run_child(
                    ["make", "-f", "Vrss_top.mk", "-j1", "CXX=g++"],
                    obj_dir, make_log, round_env,
                )
                if rc != 0:
                    raise RuntimeError(f"make failed N={n} r={round_no}, rc={rc}, log={make_log}")

                with probe_csv.open(newline="", encoding="utf-8") as handle:
                    probes = list(csv.DictReader(handle))
                if not probes:
                    raise RuntimeError("compiler probe recorded no subprograms")
                all_probes.extend(probes)
                compile_probes = [p for p in probes if p["tool"] in {"cc1plus", "as"}]
                link_probes = [p for p in probes if p["tool"] in {"collect2", "ld"}]
                if not compile_probes or not link_probes:
                    raise RuntimeError(f"missing compile/link probes: {[p['tool'] for p in probes]}")
                if any(int(p["exit_code"]) != 0 for p in probes):
                    raise RuntimeError("a compiler probe failed")
                compile_rss = max(int(p["maxrss_kb"]) for p in compile_probes)
                link_rss = max(int(p["maxrss_kb"]) for p in link_probes)
                compile_wall = sum(float(p["wall_s"]) for p in compile_probes)
                link_wall = sum(float(p["wall_s"]) for p in link_probes)

                runtime_log = round_dir / "runtime.log"
                sim_argv = ["./Vrss_top", "--lanes", str(n), "--cycles", str(args.cycles)]
                rc, _outer_rss, _outer_wall = run_child(
                    [str(launcher), *sim_argv], obj_dir, runtime_log, round_env,
                    display=sim_argv,
                )
                if rc != 0:
                    raise RuntimeError(f"simulation failed N={n} r={round_no}, rc={rc}, log={runtime_log}")
                runtime_text = runtime_log.read_text(encoding="utf-8", errors="replace")
                parsed = parse_runtime(runtime_text)
                if parsed["launcher_exit"] != 0:
                    raise RuntimeError("launcher reported a nonzero simulation exit")
                runtime_rss = parsed["launcher_peak_kb"]
                runtime_wall = parsed["launcher_wall_s"]

                if n == 16 and round_no == 1:
                    control_log = round_dir / "control-input-add1.log"
                    control_argv = [
                        "./Vrss_top", "--lanes", str(n), "--cycles", str(args.cycles),
                        "--input-add", "1",
                    ]
                    rc, _outer_rss, _outer_wall = run_child(
                        [str(launcher), *control_argv], obj_dir, control_log, round_env,
                        display=control_argv,
                    )
                    if rc != 0:
                        raise RuntimeError("input-change control failed")
                    control_text = control_log.read_text(encoding="utf-8", errors="replace")
                    control = parse_runtime(control_text)
                    append_csv(args.out / "input-control.csv", [
                        "n", "cycles", "input_add", "signature", "runtime_peak_kb", "runtime_wall_s",
                    ], {
                        "n": n, "cycles": args.cycles, "input_add": 1,
                        "signature": control["signature"],
                        "runtime_peak_kb": control["launcher_peak_kb"],
                        "runtime_wall_s": f"{control['launcher_wall_s']:.6f}",
                    })

                row = {
                    "n": n, "round": round_no, "cycles": args.cycles, "input_add": 0,
                    "signature": parsed["signature"], "gen_peak_kb": gen_rss,
                    "compile_peak_kb": compile_rss, "link_peak_kb": link_rss,
                    "runtime_peak_kb": runtime_rss, "gen_wall_s": f"{gen_wall:.6f}",
                    "compile_wall_s": f"{compile_wall:.6f}", "link_wall_s": f"{link_wall:.6f}",
                    "runtime_wall_s": f"{runtime_wall:.6f}",
                    "root_bytes": parsed["root_bytes"], "top_bytes": parsed["top_bytes"],
                    "rss_before_kb": parsed["rss_before_kb"],
                    "rss_after_ctor_kb": parsed["rss_after_ctor_kb"],
                    "rss_final_kb": parsed["rss_final_kb"],
                    "self_peak_kb": parsed["self_peak_kb"],
                    "generated_cpp_bytes": metrics["generated_cpp_bytes"],
                    "generated_cpp_lines": metrics["generated_cpp_lines"],
                    "root_header_bytes": metrics["root_header_bytes"],
                    "array_fields": metrics["array_fields"],
                    "lane_indices": metrics["lane_indices"],
                    "state0_mentions": metrics["state0_mentions"],
                    "state1_mentions": metrics["state1_mentions"],
                }
                append_csv(args.out / "runs.csv", FIELDS, row)

                dest = logs_out / f"N{n:02d}"
                dest.mkdir(exist_ok=True)
                for source, name in [
                    (gen_log, "generate.log"), (make_log, "build.log"),
                    (runtime_log, "runtime.log"),
                ]:
                    text = source.read_text(encoding="utf-8", errors="replace")
                    text = text.replace(str(round_dir), "$WORK")
                    (dest / f"r{round_no}-{name}").write_text(text, encoding="utf-8")
                if n == 16 and round_no == 1:
                    text = control_log.read_text(encoding="utf-8", errors="replace")
                    (dest / "r1-control-input-add1.log").write_text(text, encoding="utf-8")
                structure = dest / f"r{round_no}-root-fields.txt"
                structure.write_text(
                    f"# N={n} round={round_no}; selected lines from generated Vrss_top___024root.h\n"
                    f"# array_fields={metrics['array_fields']}; "
                    f"lane_indices={metrics['lane_indices']}; "
                    f"state0_mentions={metrics['state0_mentions']}; "
                    f"state1_mentions={metrics['state1_mentions']}; "
                    f"root_header_bytes={metrics['root_header_bytes']}\n"
                    + metrics["root_evidence"] + "\n",
                    encoding="utf-8",
                )
                print(json.dumps({k: row[k] for k in [
                    "n", "round", "gen_peak_kb", "compile_peak_kb",
                    "link_peak_kb", "runtime_peak_kb", "root_bytes", "signature",
                ]}), flush=True)
                if not args.keep_work:
                    shutil.rmtree(round_dir)

        probe_fields = ["n", "round", "tool", "subject", "exit_code", "wall_s", "maxrss_kb"]
        with (args.out / "compiler-processes.csv").open("w", newline="", encoding="utf-8") as handle:
            writer = csv.DictWriter(handle, fieldnames=probe_fields)
            writer.writeheader()
            writer.writerows(all_probes)
        write_summary(args.out)
        print(f"DONE: {args.out}", flush=True)
    finally:
        if not args.keep_work:
            shutil.rmtree(work_root, ignore_errors=True)
        else:
            print(f"work retained: {work_root}", flush=True)


if __name__ == "__main__":
    main()
