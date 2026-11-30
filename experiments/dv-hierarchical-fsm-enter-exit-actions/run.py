import os
import xml.etree.ElementTree as ET
from pathlib import Path

from cocotb_tools.runner import get_runner


ROOT = Path(__file__).resolve().parent


def main():
    runner = get_runner("icarus")
    runner.build(
        sources=[ROOT / "hierarchical_fsm.sv"],
        hdl_toplevel="hierarchical_fsm",
        always=True,
        build_dir=ROOT / "build",
        build_args=["-g2012"],
    )
    selected = os.environ.get("TESTCASE")
    result_file = ROOT / "results" / (
        "negative.xml" if selected == "test_duplicate_exit_rejected" else "results.xml"
    )
    runner.test(
        hdl_toplevel="hierarchical_fsm",
        test_module="test_hierarchical_fsm",
        testcase=selected.split(",") if selected else None,
        test_dir=ROOT,
        results_xml=result_file,
    )
    root = ET.parse(result_file).getroot()
    failures = sum(
        int(suite.attrib.get("failures", 0)) + int(suite.attrib.get("errors", 0))
        for suite in root.iter("testsuite")
    )
    if failures:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
