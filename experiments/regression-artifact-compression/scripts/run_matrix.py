#!/usr/bin/env python3
"""测量 gzip/zstd 的压缩、解压成本，并检查二次压缩和截断流。"""

import argparse
import csv
import hashlib
import json
import os
import platform
import resource
import statistics
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

LEVELS = {"gzip": [1, 6, 9], "zstd": [1, 3, 19]}
RUN_FIELDS = [
    "scope", "round", "group", "original_group", "tool", "level",
    "source_bytes", "source_sha256", "archive_bytes", "archive_sha256",
    "compress_wall_ms", "compress_user_ms", "compress_sys_ms", "compress_cpu_ms",
    "decompress_wall_ms", "decompress_user_ms", "decompress_sys_ms", "decompress_cpu_ms",
    "decompressed_sha256", "integrity",
]


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def cpu_seconds() -> tuple[float, float]:
    usage = resource.getrusage(resource.RUSAGE_CHILDREN)
    return usage.ru_utime, usage.ru_stime


def execute(command: list[str], cwd: Path, stdout_path: Path | None = None) -> dict:
    before_user, before_sys = cpu_seconds()
    started = time.perf_counter()
    if stdout_path is None:
        completed = subprocess.run(
            command, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, check=False,
        )
        stdout = completed.stdout
        stderr = completed.stderr
    else:
        with stdout_path.open("wb") as output:
            completed = subprocess.run(
                command, cwd=cwd, stdout=output, stderr=subprocess.PIPE,
                text=True, check=False,
            )
        stdout = ""
        stderr = completed.stderr
    wall_ms = (time.perf_counter() - started) * 1000
    after_user, after_sys = cpu_seconds()
    user_ms = (after_user - before_user) * 1000
    sys_ms = (after_sys - before_sys) * 1000
    return {
        "returncode": completed.returncode,
        "wall_ms": wall_ms,
        "user_ms": user_ms,
        "sys_ms": sys_ms,
        "cpu_ms": user_ms + sys_ms,
        "stdout": stdout,
        "stderr": stderr,
    }


def compression_command(tool: str, level: int, source: str) -> list[str]:
    if tool == "gzip":
        return ["gzip", "-n", f"-{level}", "-c", source]
    return ["zstd", "-q", "-T1", f"-{level}", "-c", source]


def decompression_command(tool: str, archive: str) -> list[str]:
    if tool == "gzip":
        return ["gzip", "-dc", archive]
    return ["zstd", "-q", "-dc", archive]


def require_success(result: dict, action: str) -> None:
    if result["returncode"] != 0:
        raise RuntimeError(f"{action} failed rc={result['returncode']}: {result['stderr']}")


def measure_case(
    work: Path, source: Path, source_sha: str, group: str, original: str,
    tool: str, level: int, round_number: int, scope: str,
    archive_name: str, restored_name: str,
) -> dict:
    archive = work / archive_name
    restored = work / restored_name
    archive.unlink(missing_ok=True)
    restored.unlink(missing_ok=True)

    compressed = execute(
        compression_command(tool, level, source.name), work, archive,
    )
    require_success(compressed, f"compress {group} {tool}-{level}")
    archive_sha = sha256_file(archive)
    decompressed = execute(
        decompression_command(tool, archive.name), work, restored,
    )
    require_success(decompressed, f"decompress {group} {tool}-{level}")
    restored_sha = sha256_file(restored)
    integrity = "ok" if restored_sha == source_sha else "HASH_MISMATCH"
    return {
        "scope": scope,
        "round": round_number,
        "group": group,
        "original_group": original,
        "tool": tool,
        "level": level,
        "source_bytes": source.stat().st_size,
        "source_sha256": source_sha,
        "archive_bytes": archive.stat().st_size,
        "archive_sha256": archive_sha,
        "compress_wall_ms": f"{compressed['wall_ms']:.3f}",
        "compress_user_ms": f"{compressed['user_ms']:.3f}",
        "compress_sys_ms": f"{compressed['sys_ms']:.3f}",
        "compress_cpu_ms": f"{compressed['cpu_ms']:.3f}",
        "decompress_wall_ms": f"{decompressed['wall_ms']:.3f}",
        "decompress_user_ms": f"{decompressed['user_ms']:.3f}",
        "decompress_sys_ms": f"{decompressed['sys_ms']:.3f}",
        "decompress_cpu_ms": f"{decompressed['cpu_ms']:.3f}",
        "decompressed_sha256": restored_sha,
        "integrity": integrity,
    }


def versions() -> dict:
    gzip = subprocess.run(["gzip", "--version"], capture_output=True, text=True, check=False)
    zstd = subprocess.run(["zstd", "--version"], capture_output=True, text=True, check=False)
    gzip_text = (gzip.stdout + gzip.stderr).strip().splitlines()[0]
    zstd_text = (zstd.stdout + zstd.stderr).strip().splitlines()[0]
    if gzip.returncode != 0 or zstd.returncode != 0:
        raise RuntimeError("gzip or zstd is unavailable")
    return {"gzip": gzip_text, "zstd": zstd_text}


def environment() -> dict:
    memory = None
    model = None
    if sys.platform == "darwin":
        memory_result = subprocess.run(["sysctl", "-n", "hw.memsize"], capture_output=True, text=True, check=False)
        model_result = subprocess.run(["sysctl", "-n", "hw.model"], capture_output=True, text=True, check=False)
        memory = int(memory_result.stdout.strip()) if memory_result.returncode == 0 else None
        model = model_result.stdout.strip() if model_result.returncode == 0 else None
    return {
        "date_utc": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
        "platform": platform.platform(),
        "system": sys.platform,
        "machine": platform.machine(),
        "hardware_model": model,
        "logical_cpus": os.cpu_count(),
        "memory_bytes": memory,
        "python": platform.python_version(),
        "compression": versions(),
        "work_directory": "$TMPDIR/regression-artifact-compression.*",
        "cache_condition": "every measured case has one unrecorded compress/decompress warmup; warm page cache",
        "timing_boundary": "CLI process wall and child user/sys CPU; output writes included, post-run SHA-256 excluded; no fsync",
        "affinity": "no CPU affinity or host isolation",
        "zstd_threads": 1,
    }


def median(values: list[float]) -> float:
    return statistics.median(values)


def summarize(rows: list[dict]) -> list[dict]:
    groups = {}
    for row in rows:
        key = (row["scope"], row["group"], row["original_group"], row["tool"], row["level"])
        groups.setdefault(key, []).append(row)
    summaries = []
    for key, items in sorted(groups.items()):
        scope, group, original, tool, level = key
        first = items[0]
        archives = [int(r["archive_bytes"]) for r in items]
        source_bytes = int(first["source_bytes"])
        summary = {
            "scope": scope,
            "group": group,
            "original_group": original,
            "tool": tool,
            "level": level,
            "rounds": len(items),
            "source_bytes": source_bytes,
            "source_sha256": first["source_sha256"],
            "archive_bytes": median(archives),
            "archive_bytes_min": min(archives),
            "archive_bytes_max": max(archives),
            "archive_sha256_stable": len({r["archive_sha256"] for r in items}) == 1,
            "ratio_median_pct": median([a / source_bytes * 100 for a in archives]),
            "savings_median_pct": median([100 - a / source_bytes * 100 for a in archives]),
        }
        for phase in ("compress", "decompress"):
            for metric in ("wall_ms", "user_ms", "sys_ms", "cpu_ms"):
                values = [float(r[f"{phase}_{metric}"]) for r in items]
                summary[f"{phase}_{metric}_median"] = median(values)
                if metric == "wall_ms":
                    summary[f"{phase}_wall_min_ms"] = min(values)
                    summary[f"{phase}_wall_max_ms"] = max(values)
        summaries.append(summary)
    return summaries


def write_summary_text(summaries: list[dict], path: Path) -> None:
    lines = [
        "group             tool level   source_MiB archive_MiB saved_%  comp_cpu_ms decomp_cpu_ms",
    ]
    for row in summaries:
        if row["scope"] != "primary":
            continue
        lines.append(
            f"{row['group']:<17} {row['tool']:<5} {row['level']:>5} "
            f"{row['source_bytes'] / MIB:>10.2f} {row['archive_bytes'] / MIB:>11.2f} "
            f"{row['savings_median_pct']:>7.2f} "
            f"{row['compress_cpu_ms_median']:>11.1f} {row['decompress_cpu_ms_median']:>13.1f}"
        )
    lines.append("")
    lines.append("recompress group       outer level  inner_bytes outer_bytes delta_bytes saved_%")
    for row in summaries:
        if row["scope"] != "recompress":
            continue
        delta = row["archive_bytes"] - row["source_bytes"]
        lines.append(
            f"{row['group']:<21} {row['tool']:<5}-{row['level']:<3} "
            f"{row['source_bytes']:>11.0f} {row['archive_bytes']:>11.0f} "
            f"{delta:>+11.0f} {row['savings_median_pct']:>7.2f}"
        )
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


MIB = 1024 * 1024


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--work", required=True, type=Path)
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--rounds", type=int, default=5)
    parser.add_argument("--recompress-rounds", type=int, default=3)
    args = parser.parse_args()
    if args.rounds < 3 or args.recompress_rounds < 3:
        parser.error("use at least three rounds")

    args.out.mkdir(parents=True, exist_ok=True)
    manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
    env = environment()
    (args.out / "environment.json").write_text(json.dumps(env, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    env_lines = [f"date_utc={env['date_utc']}", f"platform={env['platform']}"]
    if env["hardware_model"]:
        env_lines.append(f"hardware_model={env['hardware_model']}")
    env_lines.extend([
        f"logical_cpus={env['logical_cpus']}",
        f"memory_bytes={env['memory_bytes']}",
        f"python={env['python']}",
        f"gzip={env['compression']['gzip']}",
        f"zstd={env['compression']['zstd']}",
        f"cache={env['cache_condition']}",
        f"timing={env['timing_boundary']}",
        f"affinity={env['affinity']}",
    ])
    (args.out / "environment.txt").write_text("\n".join(env_lines) + "\n", encoding="utf-8")
    print("\n".join(env_lines))

    samples = {entry["group"]: entry for entry in manifest["samples"]}
    rows = []
    runs_path = args.out / "runs.csv"
    with runs_path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=RUN_FIELDS, lineterminator="\n")
        writer.writeheader()

        cases = [
            (group, entry["filename"], entry["sha256"], tool, level)
            for group, entry in samples.items()
            for tool, levels in LEVELS.items()
            for level in levels
        ]
        for round_number in range(1, args.rounds + 1):
            offset = (round_number - 1) * 3
            ordered = cases[offset % len(cases):] + cases[:offset % len(cases)]
            for group, filename, source_sha, tool, level in ordered:
                source = args.work / filename
                # 每个正式 case 第一轮前预热一次，预热数据不进入 CSV。
                if round_number == 1:
                    measure_case(
                        args.work, source, source_sha, group, "-", tool, level,
                        0, "warmup", "warmup.archive", "warmup.out",
                    )
                row = measure_case(
                    args.work, source, source_sha, group, "-", tool, level,
                    round_number, "primary", "measured.archive", "measured.out",
                )
                if row["integrity"] != "ok":
                    raise RuntimeError(f"integrity failure: {row}")
                rows.append(row)
                writer.writerow(row)
                handle.flush()
        print(f"PRIMARY rows={len(rows)} cases={len(cases)} rounds={args.rounds}")

        # 两个内层压缩流都来自同一份 irregular-text；只测代表性的 gzip -6 和 zstd -3 外层。
        inner_specs = [
            ("already-gzip", "inner.gz", "gzip", 6),
            ("already-zstd", "inner.zst", "zstd", 3),
        ]
        inner_entries = []
        for group, filename, tool, level in inner_specs:
            source = args.work / samples["irregular-text"]["filename"]
            inner = args.work / filename
            result = execute(compression_command(tool, level, source.name), args.work, inner)
            require_success(result, f"create {group}")
            check = execute(decompression_command(tool, inner.name), args.work, args.work / "inner-check.out")
            require_success(check, f"verify {group}")
            if sha256_file(args.work / "inner-check.out") != samples["irregular-text"]["sha256"]:
                raise RuntimeError(f"inner hash mismatch: {group}")
            entry = {
                "group": group,
                "filename": filename,
                "original_group": "irregular-text",
                "inner_tool": tool,
                "inner_level": level,
                "bytes": inner.stat().st_size,
                "sha256": sha256_file(inner),
            }
            inner_entries.append(entry)
            print(f"INNER group={group} bytes={entry['bytes']} sha256={entry['sha256']}")

        for round_number in range(1, args.recompress_rounds + 1):
            for index, inner in enumerate(inner_entries):
                for outer_tool, outer_level in (("gzip", 6), ("zstd", 3)):
                    source = args.work / inner["filename"]
                    if round_number == 1:
                        measure_case(
                            args.work, source, inner["sha256"], inner["group"],
                            inner["original_group"], outer_tool, outer_level,
                            0, "warmup", "warmup-outer.archive", "warmup-outer.out",
                        )
                    row = measure_case(
                        args.work, source, inner["sha256"], inner["group"],
                        inner["original_group"], outer_tool, outer_level,
                        round_number, "recompress", "outer.archive", "outer.out",
                    )
                    if row["integrity"] != "ok":
                        raise RuntimeError(f"outer integrity failure: {row}")
                    rows.append(row)
                    writer.writerow(row)
                    handle.flush()
        print(f"RECOMPRESS rows={len(rows) - len(cases) * args.rounds} rounds={args.recompress_rounds}")

    (args.out / "precompressed.json").write_text(
        json.dumps(inner_entries, ensure_ascii=False, indent=2) + "\n", encoding="utf-8",
    )

    negative_rows = []
    for inner, tool in zip(inner_entries, ("gzip", "zstd")):
        data = (args.work / inner["filename"]).read_bytes()
        truncated_name = f"truncated-{tool}.{'gz' if tool == 'gzip' else 'zst'}"
        truncated = args.work / truncated_name
        truncated.write_bytes(data[:-4096])
        test_command = ["gzip", "-t", truncated_name] if tool == "gzip" else ["zstd", "-q", "-t", truncated_name]
        test_result = execute(test_command, args.work)
        output_name = f"truncated-{tool}.out"
        decompress_result = execute(
            decompression_command(tool, truncated_name), args.work, args.work / output_name,
        )
        actual_bytes = (args.work / output_name).stat().st_size
        actual_sha = sha256_file(args.work / output_name)
        original = samples[inner["original_group"]]
        rejected = (
            test_result["returncode"] != 0
            and decompress_result["returncode"] != 0
            and actual_sha != original["sha256"]
            and actual_bytes < original["bytes"]
        )
        negative_rows.append({
            "tool": tool,
            "source_group": inner["group"],
            "truncated_bytes": 4096,
            "test_rc": test_result["returncode"],
            "decompress_rc": decompress_result["returncode"],
            "output_bytes": actual_bytes,
            "output_sha256": actual_sha,
            "expected_sha256": inner["sha256"],
            "rejected": "yes" if rejected else "no",
            "test_stderr": " ".join(test_result["stderr"].split())[:300],
        })
        print(
            f"NEGATIVE tool={tool} test_rc={test_result['returncode']} "
            f"decompress_rc={decompress_result['returncode']} rejected={'yes' if rejected else 'no'}"
        )
        if not rejected:
            raise RuntimeError(f"truncated stream was not rejected: {tool}")

    with (args.out / "negative-controls.csv").open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(negative_rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(negative_rows)

    for inner in inner_entries:
        if sha256_file(args.work / inner["filename"]) != inner["sha256"]:
            raise RuntimeError(f"original compressed evidence changed: {inner['group']}")

    summaries = summarize(rows)
    summary_fields = list(summaries[0])
    with (args.out / "summary.csv").open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=summary_fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(summaries)
    write_summary_text(summaries, args.out / "summary.txt")
    print(
        f"MATRIX-ALL-OK primary_cases={len(cases)} primary_rounds={args.rounds} "
        f"recompress_cases={len(inner_entries) * 2} recompress_rounds={args.recompress_rounds} "
        "integrity=sha256-ok negative=rejected"
    )


if __name__ == "__main__":
    main()
