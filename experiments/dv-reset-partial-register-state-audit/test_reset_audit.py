import os
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ReadOnly, RisingEdge, Timer


# cycle: (rst_n, in_valid, in_data). Each value is launched before that cycle's rising edge.
PLAN = {
    0: (0, 0, 0x00),
    1: (0, 0, 0x00),
    2: (1, 1, 0x11),
    3: (0, 0, 0x00),
    4: (0, 0, 0x00),
    5: (1, 0, 0x00),
    6: (1, 1, 0xA5),
    7: (1, 0, 0x00),
    8: (0, 0, 0x00),
    9: (0, 0, 0x00),
    10: (1, 0, 0x00),
    11: (1, 0, 0x00),
    12: (1, 1, 0x5A),
    13: (0, 0, 0x00),
    14: (0, 0, 0x00),
    15: (1, 1, 0xC3),
    16: (1, 0, 0x00),
}


@cocotb.test()
async def partial_reset_transaction_audit(dut):
    """Scoreboard state comes only from the stimulus, never from DUT internals."""
    variant = os.environ["VARIANT"]
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst_n.value = 0
    dut.in_valid.value = 0
    dut.in_data.value = 0

    errors = 0
    driven = 0
    outputs = 0
    reset_pulses = 0
    hold_checks = 0
    previous_rst = 1
    previous_data = None
    next_tx_id = 1

    for cycle in range(17):
        rst_n, in_valid, in_data = PLAN[cycle]
        dut.rst_n.value = rst_n
        dut.in_valid.value = in_valid
        dut.in_data.value = in_data
        await RisingEdge(dut.clk)
        await ReadOnly()

        actual_rst = int(dut.rst_n.value)
        actual_in_valid = int(dut.in_valid.value)
        actual_in_data = int(dut.in_data.value)
        actual_valid = int(dut.out_valid.value)
        actual_data = int(dut.out_data.value)

        if actual_rst == 0 and previous_rst == 1:
            reset_pulses += 1
            cocotb.log.info(f"RESET cycle={cycle} action=ASSERT")
        previous_rst = actual_rst

        expected_valid = bool(actual_rst and actual_in_valid)
        expected_data = actual_in_data if expected_valid else None
        tx_id = "none"
        if expected_valid:
            tx_id = next_tx_id
            next_tx_id += 1
            driven += 1
            cocotb.log.info(f"TX cycle={cycle} id={tx_id} data=0x{actual_in_data:02X}")

        cycle_errors = 0
        if actual_valid != int(expected_valid):
            cycle_errors += 1
        if expected_valid and actual_valid and actual_data != expected_data:
            cycle_errors += 1
        if variant == "full" and not actual_rst and actual_data != 0:
            cycle_errors += 1

        verdict = "PASS" if cycle_errors == 0 else "FAIL"
        expected_text = f"0x{expected_data:02X}" if expected_data is not None else "none"
        cocotb.log.info(
            f"SAMPLE variant={variant} cycle={cycle} rst_n={actual_rst} "
            f"in_valid={actual_in_valid} in_data=0x{actual_in_data:02X} "
            f"out_valid={actual_valid} out_data=0x{actual_data:02X} "
            f"expected_valid={int(expected_valid)} expected_data={expected_text} "
            f"verdict={verdict}"
        )
        if actual_valid:
            outputs += 1
            cocotb.log.info(
                f"OUT cycle={cycle} expected_id={tx_id} data=0x{actual_data:02X}"
            )
        elif previous_data is not None and actual_data == previous_data:
            hold_checks += 1
            cocotb.log.info(
                f"HOLD cycle={cycle} out_data=0x{actual_data:02X} verdict=LEGAL"
            )
        previous_data = actual_data
        errors += cycle_errors
        await Timer(1, unit="ns")

    cocotb.log.info(
        f"RESULT variant={variant} cycles=17 resets={reset_pulses} driven={driven} "
        f"outputs={outputs} legal_holds={hold_checks} errors={errors}"
    )
    assert errors == 0, f"{variant}: {errors} transaction/reset checks failed"
