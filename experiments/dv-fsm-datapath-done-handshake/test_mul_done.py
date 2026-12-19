import csv
import os
from collections import deque
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge


TIMEOUT_CYCLES = 100


class Stimulus:
    """Directed levels; only the first cycle of a held start creates an expectation."""

    def __init__(self):
        self.levels = {}
        self.requests = {}
        self.expected_overflow_cycles = []

    def request(self, cycle, a, b, hold=1, expect_overflow=False):
        for offset in range(hold):
            c = cycle + offset
            if c in self.levels:
                raise ValueError(f"overlapping start levels at cycle {c}")
            self.levels[c] = (a, b)
        self.requests[cycle] = (a, b)
        if expect_overflow:
            if hold != 1:
                raise ValueError("an overflow expectation needs one request edge")
            self.expected_overflow_cycles.append(cycle)

    def apply(self, dut, cycle):
        level = self.levels.get(cycle)
        if level is None:
            dut.start.value = 0
            return
        a, b = level
        dut.start.value = 1
        dut.a.value = a
        dut.b.value = b


class Scoreboard:
    def __init__(self, dut, name, expected_overflow_cycles=()):
        self.dut = dut
        self.name = name
        self.expected_overflow_cycles = list(expected_overflow_cycles)
        self.overflow_cycles = []
        self.to_accept = deque()
        self.outstanding = deque()
        self.errors = []
        self.accept_cycles = []
        self.accept_pulses = 0
        self.done_cycles = []
        self.done_pulses = 0
        self.start_high_cycles = []
        self.product_checks = 0
        self.valid_completed = 0
        self.previous_accept = 0
        self.previous_done = 0

        events_dir = Path(os.environ.get("EVENTS_DIR", "results"))
        events_dir.mkdir(parents=True, exist_ok=True)
        run_name = os.environ.get("RUN_NAME", "local")
        safe_name = f"{name}-{run_name}".replace("/", "_")
        self.csv_path = events_dir / f"events-{safe_name}.csv"
        self.csv_file = self.csv_path.open("w", newline="", encoding="utf-8")
        self.csv_writer = csv.writer(self.csv_file)
        self.csv_writer.writerow(
            [
                "cycle",
                "start",
                "accept",
                "dp_done_debug",
                "done",
                "overflow",
                "product",
            ]
        )

    def close(self):
        self.csv_file.close()

    def bit(self, signal_name):
        raw = getattr(self.dut, signal_name).value
        if raw not in (0, 1):
            raise AssertionError(
                f"NON_BINARY {self.name} signal={signal_name} value={raw}"
            )
        return int(raw)

    def add_request(self, cycle, a, b):
        self.to_accept.append({"a": a, "b": b, "request_cycle": cycle})

    def fail(self, message):
        self.errors.append(message)
        print(f"SCOREBOARD ERROR {self.name}: {message}", flush=True)

    def sample(self, cycle):
        start = self.bit("start")
        accept = self.bit("accept")
        done = self.bit("done")
        overflow = self.bit("overflow")
        dp_done = self.bit("dp_done")

        if start:
            self.start_high_cycles.append(cycle)

        if accept:
            self.accept_cycles.append(cycle)
            if self.previous_accept:
                self.fail(f"accept_not_single_cycle cycle={cycle}")
            else:
                self.accept_pulses += 1
            if not self.to_accept:
                self.fail(f"unexpected_accept cycle={cycle} queue_empty")
            else:
                request = self.to_accept.popleft()
                self.outstanding.append(request)
        self.previous_accept = accept

        if done:
            self.done_cycles.append(cycle)
            if self.previous_done:
                self.fail(
                    f"done_not_single_cycle cycle={cycle} "
                    f"previous_cycle={cycle - 1}"
                )
            else:
                self.done_pulses += 1
            if not self.outstanding:
                self.fail(f"unexpected_done cycle={cycle} outstanding_empty")
            else:
                request = self.outstanding.popleft()
                actual = int(self.dut.product.value)
                expected = request["a"] * request["b"]
                self.product_checks += 1
                if actual != expected:
                    self.fail(
                        "product_mismatch "
                        f"cycle={cycle} request_cycle={request['request_cycle']} "
                        f"a={request['a']} b={request['b']} "
                        f"actual={actual} expected={expected}"
                    )
                else:
                    self.valid_completed += 1
        self.previous_done = done

        if overflow:
            self.overflow_cycles.append(cycle)
            if cycle not in self.expected_overflow_cycles:
                self.fail(f"unexpected_overflow cycle={cycle}")

        self.csv_writer.writerow(
            [
                cycle,
                start,
                accept,
                dp_done,
                done,
                overflow,
                int(self.dut.product.value),
            ]
        )
        self.csv_file.flush()

    def finish(self, expected_requests, offered_requests=None):
        if len(self.to_accept) != 0:
            self.fail(
                f"pending_requests_at_end={len(self.to_accept)} "
                f"details={list(self.to_accept)}"
            )
        if len(self.outstanding) != 0:
            self.fail(
                f"outstanding_at_end={len(self.outstanding)} "
                f"details={list(self.outstanding)}"
            )
        if len(self.accept_cycles) != expected_requests:
            self.fail(
                f"accept_count observed={len(self.accept_cycles)} "
                f"expected={expected_requests} cycles={self.accept_cycles}"
            )
        if len(self.done_cycles) != expected_requests:
            self.fail(
                f"done_high_cycles observed={len(self.done_cycles)} "
                f"expected={expected_requests} cycles={self.done_cycles}"
            )
        if self.valid_completed != expected_requests:
            self.fail(
                f"valid_completions observed={self.valid_completed} "
                f"expected={expected_requests}"
            )
        expected_overflows = sorted(self.expected_overflow_cycles)
        if self.overflow_cycles != expected_overflows:
            self.fail(
                f"overflow_cycles observed={self.overflow_cycles} "
                f"expected={expected_overflows}"
            )

        if self.errors:
            first = self.errors[0]
            raise AssertionError(
                f"SCOREBOARD FAIL {self.name} first_error={first} "
                f"error_count={len(self.errors)} errors={self.errors}"
            )

        print(
            f"SCOREBOARD PASS {self.name}: accepted={expected_requests} "
            f"offered={offered_requests} "
            f"accept_pulses={self.accept_pulses} done_pulses={self.done_pulses} "
            f"done_high_cycles={len(self.done_cycles)} "
            f"overflow_cycles={self.overflow_cycles} "
            f"product_checks={self.product_checks} "
            f"accept_cycles={self.accept_cycles} done_cycles={self.done_cycles}",
            flush=True,
        )


async def reset(dut):
    dut.start.value = 0
    dut.a.value = 0
    dut.b.value = 0
    dut.rst_n.value = 0
    for _ in range(2):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


async def run_scenario(
    dut,
    name,
    stimulus,
    expected_requests,
    same_cycle=None,
    required_start_cycles=(),
):
    accepted_requests = expected_requests - len(
        stimulus.expected_overflow_cycles
    )
    clock_task = cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    scoreboard = Scoreboard(
        dut, name, stimulus.expected_overflow_cycles
    )

    def add_expected_request(cycle):
        if cycle in stimulus.expected_overflow_cycles:
            return
        a, b = stimulus.requests[cycle]
        scoreboard.add_request(cycle, a, b)

    try:
        await reset(dut)
        cycle = 1
        stimulus.apply(dut, cycle)
        if cycle in stimulus.requests:
            add_expected_request(cycle)

        drain_until = None
        while cycle <= TIMEOUT_CYCLES:
            await RisingEdge(dut.clk)
            await ReadOnly()
            scoreboard.sample(cycle)

            if (
                scoreboard.valid_completed == accepted_requests
                and drain_until is None
            ):
                drain_until = cycle + 10
            if drain_until is not None and cycle >= drain_until:
                break
            if cycle == TIMEOUT_CYCLES:
                break

            await FallingEdge(dut.clk)
            cycle += 1
            stimulus.apply(dut, cycle)
            if cycle in stimulus.requests:
                add_expected_request(cycle)

        if scoreboard.valid_completed < accepted_requests:
            raise AssertionError(
                f"SCOREBOARD TIMEOUT {name} cycle={cycle} "
                f"valid_completed={scoreboard.valid_completed}/{accepted_requests} "
                f"pending_to_accept={len(scoreboard.to_accept)} "
                f"outstanding={len(scoreboard.outstanding)} "
                f"accept_cycles={scoreboard.accept_cycles} "
                f"done_cycles={scoreboard.done_cycles} "
                f"errors={scoreboard.errors}"
            )

        if same_cycle is not None:
            assert same_cycle in scoreboard.start_high_cycles, (
                f"STIMULUS ERROR {name}: start was not high at cycle {same_cycle}"
            )
            assert same_cycle in scoreboard.done_cycles, (
                f"STIMULUS ERROR {name}: done was not high at cycle {same_cycle}; "
                f"done_cycles={scoreboard.done_cycles}"
            )

        for start_cycle in required_start_cycles:
            assert start_cycle in scoreboard.start_high_cycles, (
                f"STIMULUS ERROR {name}: start was not high at cycle {start_cycle}"
            )

        scoreboard.finish(accepted_requests, expected_requests)
    finally:
        scoreboard.close()
        clock_task.cancel()


@cocotb.test()
async def test_held_start(dut):
    """A ten-cycle start level is one request; a later rising edge starts another."""
    stimulus = Stimulus()
    stimulus.request(1, 13, 11, hold=10)
    stimulus.request(20, 5, 6, hold=2)
    await run_scenario(dut, "held_start", stimulus, expected_requests=2)


@cocotb.test()
async def test_early_pending(dut):
    """A request while RUN is stored once and cannot be lost at completion."""
    stimulus = Stimulus()
    stimulus.request(1, 15, 15)
    stimulus.request(3, 7, 9)
    stimulus.request(22, 12, 13)
    await run_scenario(dut, "early_pending", stimulus, expected_requests=3)


@cocotb.test()
async def test_completion_back_to_back(dut):
    """The second start is high on the same sampling edge as the first done."""
    stimulus = Stimulus()
    stimulus.request(1, 6, 13)
    stimulus.request(7, 11, 14)
    await run_scenario(
        dut,
        "completion_back_to_back",
        stimulus,
        expected_requests=2,
        same_cycle=7,
    )


@cocotb.test()
async def test_wait_low_request(dut):
    """A start during WAIT_LOW is accepted directly or stored in pending."""
    stimulus = Stimulus()
    stimulus.request(1, 4, 11)
    stimulus.request(8, 8, 7)
    await run_scenario(
        dut,
        "wait_low_request",
        stimulus,
        expected_requests=2,
        required_start_cycles=(8,),
    )


@cocotb.test()
async def test_wait_low_drain_back_to_back(dut):
    """A new edge on the pending-drain edge refills the freed pending slot."""
    drain_cycle = 9 if int(os.environ.get("DONE_HOLD", "0")) else 8
    stimulus = Stimulus()
    stimulus.request(1, 3, 13)
    stimulus.request(3, 5, 7)
    stimulus.request(drain_cycle, 9, 6)
    await run_scenario(
        dut,
        "wait_low_drain_back_to_back",
        stimulus,
        expected_requests=3,
        required_start_cycles=(drain_cycle,),
    )


@cocotb.test()
async def test_pending_overflow(dut):
    """A third offered request is rejected while the sole pending slot is full."""
    stimulus = Stimulus()
    stimulus.request(1, 2, 15)
    stimulus.request(3, 6, 4)
    stimulus.request(5, 10, 9, expect_overflow=True)
    await run_scenario(
        dut,
        "pending_overflow",
        stimulus,
        expected_requests=3,
        required_start_cycles=(5,),
    )
