import json
import os
from pathlib import Path

import pytest
from cocotb_tools.runner import get_runner

ROOT = Path(__file__).resolve().parent
SPEC = json.loads((ROOT / "requirements.json").read_text(encoding="utf-8"))
CASES = [(item["id"], item["cocotb_test"]) for item in SPEC["requirements"]]


@pytest.mark.parametrize(("requirement_id", "testcase"), CASES, ids=[item[0] for item in CASES])
def test_requirement(requirement_id, testcase):
    """每个 pytest 参数只运行规格中绑定的 cocotb 用例。"""
    work_root = Path(os.environ.get("WORK_ROOT", ROOT / ".work"))
    phase = os.environ.get("TRACE_PHASE", "manual")
    build_dir = work_root / phase / requirement_id
    trace_results = os.environ.get("TRACE_RESULTS_DIR")
    if trace_results:
        result_xml = Path(trace_results).resolve() / f"{phase}.{requirement_id}.cocotb.xml"
    else:
        result_xml = build_dir / "cocotb.xml"
    defines = {"BREAK_DONE_PULSE": 1} if os.environ.get("BREAK_DONE_PULSE") == "1" else {}

    runner = get_runner("icarus")
    runner.build(
        sources=[ROOT / "request_controller.v"],
        hdl_toplevel="request_controller",
        build_dir=build_dir,
        defines=defines,
        always=True,
        timescale=("1ns", "1ps"),
    )
    runner.test(
        hdl_toplevel="request_controller",
        test_module="test_controller",
        testcase=testcase,
        build_dir=build_dir,
        test_dir=ROOT,
        results_xml=str(result_xml),
    )
