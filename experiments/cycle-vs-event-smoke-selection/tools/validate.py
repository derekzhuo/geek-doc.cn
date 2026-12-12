#!/usr/bin/env python3
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / "results"


def read(name):
    return (RESULTS / name).read_text(encoding="utf-8", errors="replace")


def parse_result(name):
    for line in read(name).splitlines():
        if line.startswith("RESULT "):
            parsed = {}
            for item in line.split()[1:]:
                key, value = item.split("=", 1)
                parsed[key] = value
            return parsed
    raise AssertionError(f"missing RESULT in {name}")


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def main():
    functional = [
        parse_result("functional-icarus.log"),
        parse_result("functional-verilator.log"),
    ]
    comparable_keys = ("cycles", "errors", "checksum", "valid_count")
    functional_observations = [
        {key: result[key] for key in comparable_keys}
        for result in functional
    ]
    require(functional_observations[0] == functional_observations[1],
            "functional results differ")
    require(functional[0]["errors"] == "0", "functional vector reported errors")
    require(functional[0]["cycles"] == "4096", "unexpected functional vector length")
    require(functional[0]["checksum"] == "732c", "unexpected functional checksum")
    require(functional[0]["valid_count"] == "2071", "unexpected functional valid count")

    bench_lines = [
        line.split()
        for line in read("bench.tsv").splitlines()[1:]
        if line.strip()
    ]
    require(bench_lines, "bench.tsv contains no benchmark runs")
    by_engine = {"icarus": [], "verilator": []}
    bench_cycles = {row[3] for row in bench_lines}
    bench_checksums = {row[4] for row in bench_lines}
    bench_valid_counts = {row[5] for row in bench_lines}
    require(len(bench_cycles) == 1, "benchmark cycle counts differ")
    require(len(bench_checksums) == 1, "benchmark checksums differ")
    require(len(bench_valid_counts) == 1, "benchmark valid counts differ")
    for engine, round_id, wall_ms, cycles, checksum, valid_count in bench_lines:
        require(engine in by_engine, f"unknown engine {engine}")
        require(float(wall_ms) > 0, f"non-positive wall time: {wall_ms}")
        by_engine[engine].append(engine)
    require(by_engine["icarus"], "Icarus benchmark runs are missing")
    require(by_engine["verilator"], "Verilator benchmark runs are missing")
    require(len(by_engine["icarus"]) == len(by_engine["verilator"]),
            "Icarus and Verilator benchmark round counts differ")
    if bench_cycles == {"500000"}:
        require(len(by_engine["icarus"]) == 7, "default profile needs 7 rounds per engine")
        require(bench_checksums == {"a0f2"}, "default benchmark checksum changed")
        require(bench_valid_counts == {"249877"}, "default benchmark valid count changed")

    icarus_delay = read("delay_probe-icarus.log")
    verilator_delay = read("delay_probe-verilator-timing.log")
    verilator_delay_no_timing = read("delay_probe-verilator-no-timing.log")
    require("DELAY_EVENT t=10000 a=0 y=0" in icarus_delay, "Icarus did not filter narrow pulse")
    require("DELAY_EVENT t=8000" not in icarus_delay, "Icarus unexpectedly emitted narrow pulse")
    require("DELAY_EVENT t=30000 a=1 y=1" in icarus_delay, "Icarus missing long pulse")
    require("DELAY_EVENT t=8000 a=0 y=1" in verilator_delay, "Verilator timing probe changed")
    require("DELAY_EVENT t=0 a=0 y=0" in verilator_delay_no_timing, "Verilator no-timing probe changed")
    require("DELAY_EVENT t=8000" not in verilator_delay_no_timing, "no-timing mode retained delay")

    icarus_four = read("four_state_probe-icarus.log")
    verilator_four = read("four_state_probe-verilator-timing.log")
    verilator_four_no_timing = read("four_state_probe-verilator-no-timing.log")
    require("BUS_HIGHZ t=20000 q=zzzz unknown=1" in icarus_four, "Icarus high-Z probe changed")
    require("BUS_UNKNOWN t=30000 q=01x0 unknown=1" in icarus_four, "Icarus unknown probe changed")
    require("BUS_HIGHZ t=20000 q=0000 unknown=0" in verilator_four, "Verilator high-Z conversion changed")
    require("BUS_UNKNOWN t=30000 q=0100 unknown=0" in verilator_four, "Verilator unknown conversion changed")
    require("BUS_KNOWN t=0 q=0000 unknown=0" in verilator_four_no_timing, "Verilator no-timing probe changed")

    for status_name in (
        "delay_probe-verilator-timing-status.log",
        "delay_probe-verilator-no-timing-status.log",
        "four_state_probe-verilator-timing-status.log",
        "four_state_probe-verilator-no-timing-status.log",
    ):
        status = read(status_name)
        require("build_rc=0" in status and "run_rc=0" in status, f"probe failed: {status_name}")

    print("validate ok: functional, benchmark, delay and four-state probes passed")


if __name__ == "__main__":
    main()
