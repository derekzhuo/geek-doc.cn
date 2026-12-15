#!/usr/bin/env python3
import argparse
import csv
import json
from pathlib import Path
import statistics


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--results", required=True, type=Path)
    args = parser.parse_args()
    print(f"python3 scripts/verify.py --results {args.results}")

    with (args.results / "runs.csv").open(newline="", encoding="utf-8") as handle:
        rows = list(csv.DictReader(handle))
    with (args.results / "summary.csv").open(newline="", encoding="utf-8") as handle:
        summary = {row["scenario"]: row for row in csv.DictReader(handle)}
    raw = json.loads((args.results / "raw.json").read_text(encoding="utf-8"))
    assert len(rows) == 9, f"expected 9 rows, got {len(rows)}"
    assert len(raw) == len(rows)

    expected = {"shared96": 96, "shared192": 192, "isolated48": 48}
    for scenario, limit_mib in expected.items():
        group = [row for row in rows if row["scenario"] == scenario]
        assert len(group) == 3, f"{scenario}: expected 3 rounds"
        for row in group:
            assert int(row["normal_rc"]) == 0, row
            assert int(row["normal_completed"]) == 1, row
            assert int(row["leak_rc"]) == 137, row
            assert int(row["leak_oom_kill_delta"]) >= 1, row
            assert int(row["leak_oom_delta"]) >= int(row["leak_oom_kill_delta"]), row
            assert int(row["normal_container_running"]) == 1, row
            assert int(row["leak_container_running"]) == 1, row
            last_mib = int(row["leak_last_mib"])
            assert 0 < last_mib <= limit_mib, row
            leak_peak = int(row["leak_peak"])
            assert leak_peak <= limit_mib * 1024 * 1024, row
            assert leak_peak > limit_mib * 1024 * 1024 * 0.9, row

        if scenario.startswith("shared"):
            assert row["cgroup_scope"] == "shared"
            for item in group:
                assert item["normal_oom_kill_delta"] == item["leak_oom_kill_delta"], item
                assert int(item["normal_peak"]) == int(item["leak_peak"]), item
                assert int(item["normal_peak"]) > limit_mib * 1024 * 1024 * 0.95, item
        else:
            for item in group:
                assert item["cgroup_scope"] == "isolated"
                assert int(item["normal_oom_kill_delta"]) == 0, item
                assert int(item["normal_oom_delta"]) == 0, item
                assert int(item["normal_peak"]) < limit_mib * 1024 * 1024 * 0.9, item
                assert int(item["normal_docker_oom_killed"]) == 0, item

        for item in group:
            print(f"ROUND {item['scenario']} #{item['round']}: normal_rc={item['normal_rc']} "
                  f"done={item['normal_completed']} leak_rc={item['leak_rc']} "
                  f"last={item['leak_last_mib']}MiB "
                  f"normal_oom_kill={item['normal_oom_kill_delta']} "
                  f"leak_oom_kill={item['leak_oom_kill_delta']}")

        for key in ("normal_rc", "leak_rc", "normal_completed", "leak_last_mib",
                    "leak_elapsed_ms", "normal_oom_kill_delta", "leak_oom_kill_delta",
                    "normal_peak", "leak_peak"):
            values = [float(item[key]) for item in group]
            calculated = round(statistics.median(values), 3)
            recorded = float(summary[scenario][f"{key}_median"])
            assert abs(calculated - recorded) < 0.001, (scenario, key, calculated, recorded)

        print(f"CHECK {scenario}: 3 rounds, normal rc=0/completed, leak rc=137, "
              f"last={summary[scenario]['leak_last_mib_median']}MiB, "
              f"leak_oom_kill={summary[scenario]['leak_oom_kill_delta_median']}, "
              f"normal_cgroup_oom_kill={summary[scenario]['normal_oom_kill_delta_median']}")

    for item in raw:
        assert '"event":"done"' in item["normal_stdout"], item["row"]["scenario"]
        assert item["normal_stderr"] == "", item["row"]["scenario"]

    print("VERIFY ALL-OK: 9 rounds, process outcomes, cgroup events, peaks and medians agree")


if __name__ == "__main__":
    main()
