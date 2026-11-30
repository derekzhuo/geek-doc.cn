import os
import sys
from pathlib import Path

from cocotb_tools.runner import get_runner


def main():
    mode = sys.argv[1]
    if mode not in {"baseline", "full"}:
        raise SystemExit("usage: python run.py baseline|full")
    root = Path(__file__).resolve().parent
    os.environ["TEST_MODE"] = mode
    os.environ["COVERAGE_OUT"] = str(root / "results" / f"{mode}.json")
    runner = get_runner("icarus")
    runner.build(
        verilog_sources=[root / "scenario_fsm.v"],
        hdl_toplevel="scenario_fsm",
        build_dir=root / "sim_build" / mode,
        always=True,
    )
    runner.test(
        hdl_toplevel="scenario_fsm",
        test_module="tb_fsm",
        build_dir=root / "sim_build" / mode,
        test_dir=root / "sim_build" / mode,
    )


if __name__ == "__main__":
    main()
