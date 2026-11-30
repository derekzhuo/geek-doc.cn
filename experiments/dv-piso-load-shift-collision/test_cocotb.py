#!/usr/bin/env python3
from pathlib import Path

import cocotb
from cocotb.clock import Clock
from cocotb_tools.runner import get_runner
from cocotb.triggers import FallingEdge, ReadOnly, RisingEdge


@cocotb.test()
async def control_contract(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    vectors = []
    vectors_path = Path(__file__).resolve().parent / "logs" / "vectors.txt"
    for line in vectors_path.read_text(encoding="ascii").splitlines():
        if line.strip():
            cycle, label, rst_n, load, shift, data = line.split()
            vectors.append((int(cycle), label, int(rst_n), int(load), int(shift), int(data, 16)))

    active = False
    index = 0
    current_bit = 0
    current_frame = None
    frames = []
    matrix = set()
    checks = 0

    for cycle, label, rst_n, load, shift, data in vectors:
        await FallingEdge(dut.clk)
        dut.rst_n.value = rst_n
        dut.load.value = load
        dut.shift.value = shift
        dut.parallel_in.value = data
        await RisingEdge(dut.clk)
        await ReadOnly()

        if not rst_n:
            active = False
            index = 0
            current_bit = 0
            current_frame = None
        elif load:
            active = True
            index = 0
            current_bit = data >> 7
            current_frame = {"data": data, "first": cycle, "bits": 1, "last": None}
            frames.append(current_frame)
        elif shift and active:
            if index < 7:
                index += 1
                current_bit = (current_frame["data"] >> (7 - index)) & 1
                current_frame["bits"] += 1
                if index == 7:
                    current_frame["last"] = cycle
            else:
                active = False
                current_frame = None

        if label.startswith("matrix_i") and "_load" not in label and "_advance" not in label:
            fields = label.split("_")
            matrix.add((int(fields[1][1:]), int(fields[2][1]), int(fields[2][3])))

        actual = (int(dut.serial_out.value), int(dut.valid.value))
        expected = (current_bit, int(active))
        checks += 2
        assert actual == expected, (
            f"cycle={cycle} label={label} expected=bit{expected[0]}/valid{expected[1]} "
            f"actual=bit{actual[0]}/valid{actual[1]}"
        )

    assert len(vectors) == 297
    assert matrix == {(i, load, shift) for i in range(8) for load in range(2) for shift in range(2)}
    completed = [f for f in frames if f["data"] in (0xA6, 0x81, 0xF0, 0x3C) and f["last"] is not None]
    observed = [(f["data"], f["first"], f["last"], f["bits"]) for f in completed]
    assert observed == [
        (0xA6, 251, 259, 8), (0x81, 263, 270, 8),
        (0xF0, 275, 282, 8), (0x3C, 283, 290, 8),
    ]
    dut._log.info("COCOTB_REFERENCE cycles=297 matrix_cases=32 checks=%d errors=0", checks)
    for data, first, last, bits in observed:
        dut._log.info("COCOTB_FRAME data=%02x first_cycle=%d last_cycle=%d bits=%d", data, first, last, bits)
    dut._log.info("COCOTB_RESULT PASS")


def main():
    runner = get_runner("icarus")
    rtl = Path(__file__).resolve().parent / "rtl" / "piso_load_shift.sv"
    runner.build(
        sources=[rtl], hdl_toplevel="piso_load_shift",
        parameters={"FAULT_EMPTY_START": 0}, build_dir="build/cocotb", always=True,
    )
    runner.test(hdl_toplevel="piso_load_shift", test_module="test_cocotb", build_dir="build/cocotb")


if __name__ == "__main__":
    main()
