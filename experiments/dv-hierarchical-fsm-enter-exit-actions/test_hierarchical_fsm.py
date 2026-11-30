import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge


PULSE_NAMES = (
    "enter_active",
    "exit_active",
    "enter_prepare",
    "exit_prepare",
    "enter_run",
    "exit_run",
)


class PulseMonitor:
    """Count only external 0-to-1 transitions; never inspect DUT state."""

    def __init__(self, dut):
        self.dut = dut
        self.events = {name: [] for name in PULSE_NAMES}
        self.previous = {name: 0 for name in PULSE_NAMES}
        self.cycle = 0

    async def run(self):
        while True:
            await RisingEdge(self.dut.clk)
            await ReadOnly()
            self.cycle += 1
            for name in PULSE_NAMES:
                signal = getattr(self.dut, name)
                value = int(signal.value)
                assert value in (0, 1), f"{name} is not binary: {signal.value}"
                assert not (self.previous[name] and value), (
                    f"PULSE WIDTH FAIL {name}: high in cycles "
                    f"{self.cycle - 1} and {self.cycle}"
                )
                if value and not self.previous[name]:
                    self.events[name].append(self.cycle)
                self.previous[name] = value

    def check(self, expected, scenario):
        observed = {name: len(self.events[name]) for name in PULSE_NAMES}
        for name, expected_count in expected.items():
            assert observed[name] == expected_count, (
                f"CONTRACT FAIL {scenario} {name}: "
                f"observed={observed[name]} expected={expected_count} "
                f"event_cycles={self.events[name]}"
            )
        counts_a = " ".join(f"{name}={observed[name]}" for name in PULSE_NAMES[:3])
        counts_b = " ".join(f"{name}={observed[name]}" for name in PULSE_NAMES[3:])
        print(f"CONTRACT PASS {scenario}: {counts_a}")
        print(f"CONTRACT PASS {scenario}: {counts_b}")


async def reset(dut):
    dut.start.value = 0
    dut.abort.value = 0
    dut.child_done.value = 0
    dut.fault_inject.value = 0
    dut.rst_n.value = 0
    for _ in range(2):
        await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


async def step(dut):
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)


async def pulse(dut, name):
    getattr(dut, name).value = 1
    await step(dut)
    getattr(dut, name).value = 0


async def start_monitor(dut):
    monitor = PulseMonitor(dut)
    task = cocotb.start_soon(monitor.run())
    return monitor, task


def stop_monitor(task):
    task.cancel()


@cocotb.test()
async def test_normal_completion(dut):
    """PREPARE advances to RUN; child_done leaves RUN and ACTIVE once."""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    monitor, task = await start_monitor(dut)
    await reset(dut)
    await pulse(dut, "start")
    await step(dut)
    await pulse(dut, "child_done")
    await step(dut)
    monitor.check(
        {
            "enter_active": 1,
            "exit_active": 1,
            "enter_prepare": 1,
            "exit_prepare": 1,
            "enter_run": 1,
            "exit_run": 1,
        },
        "normal_completion",
    )
    stop_monitor(task)


@cocotb.test()
async def test_parent_preemption(dut):
    """Abort in RUN exits both child and parent exactly once."""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    monitor, task = await start_monitor(dut)
    await reset(dut)
    await pulse(dut, "start")
    await step(dut)
    await pulse(dut, "abort")
    await step(dut)
    monitor.check(
        {
            "enter_active": 1,
            "exit_active": 1,
            "enter_prepare": 1,
            "exit_prepare": 1,
            "enter_run": 1,
            "exit_run": 1,
        },
        "parent_preemption",
    )
    stop_monitor(task)


@cocotb.test()
async def test_reentry_after_fault(dut):
    """Starting from FAULT repeats entry actions, then completes normally."""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    monitor, task = await start_monitor(dut)
    await reset(dut)
    await pulse(dut, "start")
    await step(dut)
    await pulse(dut, "abort")
    await step(dut)
    await pulse(dut, "start")
    await step(dut)
    await pulse(dut, "child_done")
    await step(dut)
    monitor.check(
        {
            "enter_active": 2,
            "exit_active": 2,
            "enter_prepare": 2,
            "exit_prepare": 2,
            "enter_run": 2,
            "exit_run": 2,
        },
        "reentry_after_fault",
    )
    stop_monitor(task)


@cocotb.test()
async def test_duplicate_exit_rejected(dut):
    """Negative control: injected duplicate parent exit must fail the contract."""
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    monitor, task = await start_monitor(dut)
    await reset(dut)
    dut.fault_inject.value = 1
    await pulse(dut, "start")
    await step(dut)
    await pulse(dut, "abort")
    await step(dut)
    await step(dut)
    monitor.check(
        {
            "enter_active": 1,
            "exit_active": 1,
            "enter_prepare": 1,
            "exit_prepare": 1,
            "enter_run": 1,
            "exit_run": 1,
        },
        "duplicate_exit_rejected",
    )
    stop_monitor(task)
