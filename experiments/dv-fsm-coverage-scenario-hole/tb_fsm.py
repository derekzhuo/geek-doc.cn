import json
import os
from collections import Counter
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ReadOnly, RisingEdge, Timer

STATES = {
    0: "IDLE",
    1: "BUSY",
    2: "FAIL1",
    3: "FAIL2",
    4: "RECOVER",
    5: "DONE",
}
TARGET = ["FAIL1", "FAIL2", "RECOVER", "DONE"]


@cocotb.test()
async def collect_coverage(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    inputs = ["start", "fail", "recover", "abort", "ack", "maintenance"]
    for name in inputs:
        getattr(dut, name).value = 0
    dut.rst.value = 1
    await Timer(1, unit="ns")
    for _ in range(2):
        await RisingEdge(dut.clk)
    dut.rst.value = 0

    previous = "IDLE"
    vectors = []
    current_history = []
    transitions = Counter()

    def begin_vector(name):
        nonlocal current_history
        current_history = [previous]
        vectors.append({"name": name, "history": current_history})

    async def cycle(label, **values):
        nonlocal previous
        await Timer(1, unit="ns")
        for name in inputs:
            getattr(dut, name).value = values.get(name, 0)
        await RisingEdge(dut.clk)
        await ReadOnly()
        current = STATES[int(dut.state.value)]
        transitions[f"{previous}->{current}"] += 1
        current_history.append(current)
        previous = current
        cocotb.log.info("VECTOR %-24s STATE %s", label, current)

    async def normal():
        begin_vector("normal")
        await cycle("normal.start", start=1)
        await cycle("normal.success")
        await cycle("normal.ack", ack=1)

    async def single_fail():
        begin_vector("single_fail")
        await cycle("single.start", start=1)
        await cycle("single.fail1", fail=1)
        await cycle("single.success")
        await cycle("single.ack", ack=1)

    async def double_fail_recovery_fails():
        begin_vector("double_fail_recovery_fails")
        await cycle("recover_fail.start", start=1)
        await cycle("recover_fail.fail1", fail=1)
        await cycle("recover_fail.fail2", fail=1)
        await cycle("recover_fail.enter", recover=1)
        await cycle("recover_fail.fail_again", fail=1)
        await cycle("recover_fail.success")
        await cycle("recover_fail.ack", ack=1)

    async def maintenance_success():
        begin_vector("maintenance_success")
        await cycle("maintenance.enter", maintenance=1)
        await cycle("maintenance.success", ack=1)
        await cycle("maintenance.ack", ack=1)

    async def double_fail_abort():
        begin_vector("double_fail_abort")
        await cycle("abort.start", start=1)
        await cycle("abort.fail1", fail=1)
        await cycle("abort.fail2", fail=1)
        await cycle("abort.idle", abort=1)

    async def double_fail_recover_success():
        begin_vector("double_fail_recover_success")
        await cycle("target.start", start=1)
        await cycle("target.fail1", fail=1)
        await cycle("target.fail2", fail=1)
        await cycle("target.recover", recover=1)
        await cycle("target.success", ack=1)
        await cycle("target.ack", ack=1)

    await normal()
    await single_fail()
    await double_fail_recovery_fails()
    await maintenance_success()
    await double_fail_abort()
    if os.environ.get("TEST_MODE") == "full":
        await double_fail_recover_success()

    scenario_hits = sum(
        vector["history"][index:index + 4] == TARGET
        for vector in vectors
        for index in range(len(vector["history"]) - 3)
    )
    result = {
        "mode": os.environ["TEST_MODE"],
        "states": sorted({state for vector in vectors for state in vector["history"]}),
        "transitions": dict(sorted(transitions.items())),
        "scenario": "double_fail_recover_success",
        "scenario_pattern": TARGET,
        "scenario_hits": scenario_hits,
        "vectors": vectors,
    }
    output = Path(os.environ["COVERAGE_OUT"])
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    cocotb.log.info(
        "COLLECTED mode=%s states=%d transitions=%d scenario_hits=%d",
        result["mode"], len(result["states"]), len(result["transitions"]), scenario_hits
    )
