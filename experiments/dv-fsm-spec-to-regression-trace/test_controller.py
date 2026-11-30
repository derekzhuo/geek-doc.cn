import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge


async def reset_dut(dut):
    """建立同步复位后的 IDLE 观察点。"""
    dut.start.value = 0
    dut.hold.value = 1
    dut.rst_n.value = 0
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await RisingEdge(dut.clk)
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    await ReadOnly()


async def finish_transaction(dut):
    """完成一笔事务；只在 ready 返回后允许下一笔，不检查 done 脉宽。"""
    await FallingEdge(dut.clk)
    dut.start.value = 1
    dut.hold.value = 1
    await RisingEdge(dut.clk)
    await ReadOnly()
    assert dut.busy.value == 1

    await FallingEdge(dut.clk)
    dut.start.value = 0
    dut.hold.value = 0
    await RisingEdge(dut.clk)
    await ReadOnly()
    assert dut.done.value == 1

    for _ in range(3):
        if dut.ready.value == 1:
            return
        await RisingEdge(dut.clk)
        await ReadOnly()
    raise AssertionError("ready did not return within three cycles")


@cocotb.test()
async def test_reset_outputs(dut):
    """REQ-RESET-001"""
    await reset_dut(dut)
    assert dut.ready.value == 1
    assert dut.busy.value == 0
    assert dut.done.value == 0


@cocotb.test()
async def test_start_and_hold(dut):
    """REQ-START-002"""
    await reset_dut(dut)
    await FallingEdge(dut.clk)
    dut.start.value = 1
    dut.hold.value = 1
    await RisingEdge(dut.clk)
    await ReadOnly()
    assert dut.busy.value == 1
    assert dut.ready.value == 0
    assert dut.done.value == 0

    await FallingEdge(dut.clk)
    dut.start.value = 0
    for cycle in range(3):
        await RisingEdge(dut.clk)
        await ReadOnly()
        assert dut.busy.value == 1, f"hold cycle {cycle}"
        assert dut.ready.value == 0
        assert dut.done.value == 0


@cocotb.test()
async def test_done_single_cycle(dut):
    """REQ-DONE-003"""
    await reset_dut(dut)
    await FallingEdge(dut.clk)
    dut.start.value = 1
    dut.hold.value = 1
    await RisingEdge(dut.clk)
    await ReadOnly()
    assert dut.busy.value == 1

    await FallingEdge(dut.clk)
    dut.start.value = 0
    dut.hold.value = 0
    await RisingEdge(dut.clk)
    await ReadOnly()
    assert dut.done.value == 1
    assert dut.busy.value == 0
    assert dut.ready.value == 0

    await RisingEdge(dut.clk)
    await ReadOnly()
    assert dut.done.value == 0, "REQ-DONE-003: done must be a one-cycle pulse"
    assert dut.ready.value == 1
    assert dut.busy.value == 0


@cocotb.test()
async def test_two_transactions(dut):
    """REQ-RESTART-004"""
    await reset_dut(dut)
    await finish_transaction(dut)
    await finish_transaction(dut)
    assert dut.ready.value == 1
    assert dut.done.value == 0
    assert dut.busy.value == 0
