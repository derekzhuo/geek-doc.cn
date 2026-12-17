#!/usr/bin/env python3
"""Validate retained evidence and the key negative controls."""

import argparse
import json
from pathlib import Path
import sys


def as_int(case, key):
    return int(case["result"][key])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", required=True, type=Path)
    args = parser.parse_args()
    root = args.results
    summary = json.loads((root / "summary.json").read_text())
    env = json.loads((root / "environment.json").read_text())
    cases = {item["name"]: item for item in summary["results"]}
    checks = 0
    failed = []

    def check(condition, label):
        nonlocal checks
        checks += 1
        if not condition:
            failed.append(label)

    check(env["df_bytes"]["total"] == 8388608, "tmpfs total is exactly 8MiB")
    check(summary["record_size"] == 256, "record size is 256 bytes")
    planned = summary["planned_records"]
    check(planned == 50000 and summary.get("target_records_per_second") == 5000 and
          summary.get("record_interval_ns") == 200000,
          "planned input is 50000 records at the same 5000/s pacing target")

    print(f"FS total={env['df_bytes']['total']} fstype={env['mount']['fstype']} "
          f"options={env['mount']['options']}")
    print("CASE                 runner shell sim written failed errno size      last_seq")

    for name in ("none-fatal", "none-ignore", "rotate", "truncate-append",
                 "truncate-offset"):
        case = cases[name]
        files = case["final"]["files"]
        main_file = next((item for item in files if item["name"] == "sim.log"), None)
        size = main_file["size"] if main_file else 0
        last_seq = main_file["last_seq"] if main_file else None
        errno = case["result"].get("first_errno")
        print(f"{name:20s} {case['runner_rc']:6d} {case['shell_child_rc']:5d} "
              f"{case['sim_exit']:3d} {as_int(case, 'written'):7d} "
              f"{as_int(case, 'failed'):6d} {errno:>5s} {size:9d} {str(last_seq):>8s}")
        raw_stdout = (root / name / "stdout.log").read_text()
        check("SIM_RESULT" in raw_stdout and f"SIM_EXIT code={case['sim_exit']}" in raw_stdout,
              f"{name} raw stdout agrees with summary")
        check(case["post_cleanup_disk"]["used"] < 65536,
              f"{name} cleanup releases tmpfs files")

    fatal = cases["none-fatal"]
    check(fatal["runner_rc"] == 43 and fatal["shell_child_rc"] == 43 and
          fatal["sim_exit"] == 43, "ENOSPC fatal: simulator, wrapper and runner all 43")
    check(fatal["result"].get("first_errno") == "28", "none-fatal observes ENOSPC errno 28")
    check(0 < as_int(fatal, "written") < planned, "none-fatal stops before planned records")
    check(fatal["final"]["files"][0]["size"] <= 8388608,
          "none-fatal main log does not exceed tmpfs capacity")
    check(fatal["final"]["files"][0]["last_seq"] < planned - 1,
          "none-fatal lacks final ASSERT record")
    check("No space left on device" in (root / "none-fatal" / "stderr.log").read_text(),
          "none-fatal stderr retains ENOSPC diagnostic")

    ignore = cases["none-ignore"]
    check(ignore["runner_rc"] == 0 and ignore["shell_child_rc"] == 0 and
          ignore["sim_exit"] == 0 and ignore["sim_complete"],
          "ignore-errors process and wrapper both exit zero after planned loop")
    check(as_int(ignore, "write_errors") > 0 and ignore["result"].get("first_errno") == "28",
          "ignore-errors still records ENOSPC")
    check(as_int(ignore, "written") < planned and
          ignore["final"]["files"][0]["last_seq"] < planned - 1,
          "zero exit and COMPLETE marker coexist with missing final log records")
    check(as_int(ignore, "written") == as_int(fatal, "written"),
          "both no-rotation variants retain the same successful prefix")

    rotate = cases["rotate"]
    files = rotate["final"]["files"]
    check(rotate["runner_rc"] == 0 and rotate["sim_exit"] == 0,
          "bounded rotation completes successfully")
    check(rotate["result"].get("first_errno") == "0", "rotation has no write error")
    check(len(files) == 4, "rotation retains current plus three archived generations")
    check(all(item["size"] <= 1048576 for item in files),
          "every rotated generation is at most 1MiB")
    check(sum(item["size"] for item in files) <= 4 * 1048576,
          "rotation total is bounded by current plus three generations")
    main_file = next(item for item in files if item["name"] == "sim.log")
    check(main_file["last_seq"] == planned - 1, "current rotated log contains final ASSERT")
    check(all(item["last_seq"] != planned - 1 for item in files if item["name"] != "sim.log"),
          "archived generations do not contain the latest tail")
    early = next(item for item in rotate["snapshots"] if item["seq"] == 5000)
    early_files = {item["name"]: item for item in early["early_inventory"]["files"]}
    check(early_files["sim.log.1"]["first_seq"] == 0,
          "first rotation archive initially contains the HEAD prefix")
    check(early_files["sim.log"]["first_seq"] > 0,
          "current log after first rotation starts a later segment")
    print(f"ROTATE early .1 first={early_files['sim.log.1']['first_seq']} "
          f"current first={early_files['sim.log']['first_seq']}; "
          f"final files={len(files)} total={sum(item['size'] for item in files)}")

    for name, expected_size in (("truncate-append", None),
                                ("truncate-offset", planned * 256)):
        case = cases[name]
        snap = next(item for item in case["snapshots"] if item["seq"] == 24000)
        before_bytes = snap["before"]["stat_size"]
        after = snap["after_truncate"]
        main_file = case["final"]["files"][0]
        pre_records = before_bytes // 256
        remaining_records = planned - pre_records
        expected = remaining_records * 256
        logical_expected = expected if name == "truncate-append" else planned * 256
        check(case["runner_rc"] == 0 and case["sim_exit"] == 0,
              f"{name} completes after external truncation")
        check(case["result"].get("first_errno") == "0", f"{name} has no ENOSPC")
        check(before_bytes > 0 and after["stat_size"] == 0 and
              after["fd_pos"] == before_bytes,
              f"{name} truncate changes size but not the open descriptor offset")
        check(main_file["first_seq"] == pre_records,
              f"{name} retains only post-truncation records")
        expected_first_offset = 0 if name == "truncate-append" else before_bytes
        check(main_file["first_record_offset"] == expected_first_offset,
              f"{name} first post-truncation record starts at the expected offset")
        check(main_file["last_seq"] == planned - 1, f"{name} preserves final tail")
        check(main_file["size"] == logical_expected,
              f"{name} final logical size matches its offset semantics")
        if name == "truncate-append":
            check(main_file["extents"] == [{"data_start": 0, "data_end": expected}],
                  "O_APPEND truncation rewrites from offset zero without a hole")
            check(int(case["result"]["final_pos"]) == expected,
                  "O_APPEND final offset equals final file size")
        else:
            check(main_file["size"] == expected_size,
                  "non-O_APPEND final size retains the old logical offset")
            first_data = main_file["extents"][0]["data_start"] if main_file["extents"] else -1
            check(main_file["extents"] and before_bytes - 4096 <= first_data <= before_bytes,
                  "non-O_APPEND leaves a hole before post-truncation data")
            check(main_file["allocated_bytes"] <= expected + 262144,
                  "sparse hole does not consume data blocks on tmpfs")
            check(int(case["result"]["final_pos"]) == planned * 256,
                  "non-O_APPEND final offset advances from the old position")
        print(f"{name} pre_size={before_bytes} post_truncate_pos={after['fd_pos']} "
              f"final_size={main_file['size']} allocated={main_file['allocated_bytes']} "
              f"first_data={main_file['extents'][0]}")

    open_case = cases["redirect-open"]
    check(open_case["create_failure"]["errno"] == 28 and open_case["shell_rc"] == 1,
          "inode exhaustion: new stdout redirection fails and shell exits 1")
    check(not open_case["sim_started"] and "No space left on device" in open_case["stderr"],
          "failed open prevents simulator exec; ENOSPC is on shell stderr")
    write_case = cases["redirect-write"]
    check(write_case["fill_failure"]["errno"] == 28 and write_case["shell_rc"] == 1,
          "block exhaustion: shell stdout write fails and shell exits 1")
    check(write_case["output_size"] == 0 and
          "No space left on device" in write_case["stderr"],
          "redirect-write leaves empty output and diagnostic on outer stderr")
    print(f"REDIRECT open shell_rc=1 sim_started={open_case['sim_started']} "
          f"files={open_case['filler_files_created']}; "
          f"write shell_rc=1 output_bytes={write_case['output_size']}")

    large = [str(path.relative_to(root)) for path in root.rglob("*")
             if path.is_file() and path.stat().st_size > 1024 * 1024]
    check(not large, "results contain no file larger than 1MiB")
    if failed:
        for label in failed:
            print(f"FAIL {label}")
        print(f"VERIFY FAILED checks={checks} failures={len(failed)}")
        return 1
    print(f"VERIFY ALL-OK checks={checks} scenarios={len(cases)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
