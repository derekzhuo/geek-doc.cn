import ast
import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
SPEC = json.loads((ROOT / "requirements.json").read_text(encoding="utf-8"))
REQUIREMENTS = {item["id"]: item for item in SPEC["requirements"]}
EXPECTED_IDS = set(REQUIREMENTS)
EXPECTED_FAILURES = {
    "baseline": (0, set()),
    "failure": (1, {"REQ-DONE-003"}),
    "recovered": (0, set()),
}


def single_testsuite(root, source):
    if root.tag == "testsuite":
        return root
    suites = root.findall("testsuite")
    if len(suites) != 1:
        raise ValueError(f"XML_SUITE_COUNT source={source} actual={len(suites)} expected=1")
    return suites[0]


def checked_suite_counts(suite, cases, source):
    counts = {
        "tests": len(cases),
        "skipped": sum(case.find("skipped") is not None for case in cases),
        "failures": sum(case.find("failure") is not None for case in cases),
        "errors": sum(case.find("error") is not None for case in cases),
    }
    for key, actual in counts.items():
        declared = int(suite.attrib.get(key, "0"))
        if declared != actual:
            raise ValueError(
                f"XML_{key.upper()}_COUNT_MISMATCH source={source} declared={declared} actual={actual}"
            )


def registered_cocotb_tests():
    tree = ast.parse((ROOT / "test_controller.py").read_text(encoding="utf-8"))
    found = set()
    for node in ast.walk(tree):
        if not isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            continue
        for decorator in node.decorator_list:
            target = decorator.func if isinstance(decorator, ast.Call) else decorator
            if isinstance(target, ast.Attribute) and target.attr == "test":
                found.add(node.name)
    return found


def pytest_results(phase):
    source = f"{phase}.xml"
    root = ET.parse(RESULTS / source).getroot()
    suite = single_testsuite(root, source)
    cases = list(suite.iter("testcase"))
    checked_suite_counts(suite, cases, source)
    outcomes = {}
    for case in cases:
        match = re.search(r"\[(REQ-[A-Z]+-\d{3})\]", case.attrib.get("name", ""))
        if not match:
            raise ValueError(f"PYTEST_ID_MISSING source={source} case={case.attrib}")
        requirement_id = match.group(1)
        if requirement_id in outcomes:
            raise ValueError(f"PYTEST_ID_DUPLICATE source={source} id={requirement_id}")
        if case.find("skipped") is not None:
            raise ValueError(f"PYTEST_SKIPPED_CASE phase={phase} id={requirement_id}")
        failed = case.find("failure") is not None or case.find("error") is not None
        outcomes[requirement_id] = "FAIL" if failed else "PASS"
    return outcomes


def check_actual_cocotb_result(phase, requirement_id, pytest_outcome):
    source = f"{phase}.{requirement_id}.cocotb.xml"
    root = ET.parse(RESULTS / source).getroot()
    suite = single_testsuite(root, source)
    cases = list(suite.iter("testcase"))
    checked_suite_counts(suite, cases, source)
    if len(cases) != 1:
        raise ValueError(
            f"COCOTB_TEST_COUNT phase={phase} id={requirement_id} actual={len(cases)} expected=1"
        )
    case = cases[0]
    expected_test = REQUIREMENTS[requirement_id]["cocotb_test"]
    actual_test = case.attrib.get("name", "")
    if actual_test != expected_test:
        raise ValueError(
            f"ACTUAL_TEST_MISMATCH phase={phase} id={requirement_id} "
            f"expected={expected_test} actual={actual_test}"
        )
    if case.find("skipped") is not None:
        raise ValueError(f"COCOTB_SKIPPED_CASE phase={phase} id={requirement_id}")
    failed = case.find("failure") is not None or case.find("error") is not None
    cocotb_outcome = "FAIL" if failed else "PASS"
    if cocotb_outcome != pytest_outcome:
        raise ValueError(
            f"RESULT_DISAGREE phase={phase} id={requirement_id} "
            f"pytest={pytest_outcome} cocotb={cocotb_outcome}"
        )


def main():
    if len(REQUIREMENTS) != len(SPEC["requirements"]):
        raise ValueError("SPEC_ID_DUPLICATE")
    test_functions = registered_cocotb_tests()
    mapped_functions = {item["cocotb_test"] for item in SPEC["requirements"]}
    if len(mapped_functions) != len(EXPECTED_IDS):
        raise ValueError("SPEC_TEST_MAPPING_NOT_BIJECTIVE")
    if not mapped_functions <= test_functions:
        raise ValueError(f"COCOTB_FUNCTION_MISSING ids={sorted(mapped_functions - test_functions)}")
    print(f"MAPPING_OK requirements={len(EXPECTED_IDS)} unique_cocotb_tests={len(mapped_functions)}")

    for phase, (expected_rc, expected_failures) in EXPECTED_FAILURES.items():
        raw_rc = int((RESULTS / f"{phase}.exitcode").read_text(encoding="ascii").strip())
        outcomes = pytest_results(phase)
        if raw_rc != expected_rc:
            raise ValueError(f"RAW_EXIT_MISMATCH phase={phase} actual={raw_rc} expected={expected_rc}")
        if set(outcomes) != EXPECTED_IDS:
            raise ValueError(
                f"RESULT_ID_SET_MISMATCH phase={phase} actual={sorted(outcomes)} expected={sorted(EXPECTED_IDS)}"
            )
        for requirement_id, outcome in outcomes.items():
            check_actual_cocotb_result(phase, requirement_id, outcome)
        print(f"COCOTB_BINDING_OK phase={phase} actual_tests={len(outcomes)}")
        failed = {key for key, value in outcomes.items() if value == "FAIL"}
        if failed != expected_failures:
            raise ValueError(
                f"FAILURE_SET_MISMATCH phase={phase} actual={sorted(failed)} expected={sorted(expected_failures)}"
            )
        passed = len(outcomes) - len(failed)
        print(
            f"RESULT_OK phase={phase} raw_exit={raw_rc} total={len(outcomes)} "
            f"passed={passed} failed={len(failed)} skipped=0 failed_ids={','.join(sorted(failed)) or 'none'}"
        )

    if pytest_results("failure")["REQ-DONE-003"] != "FAIL":
        raise ValueError("INJECTED_SYMPTOM_MISSING id=REQ-DONE-003")
    if pytest_results("recovered")["REQ-DONE-003"] != "PASS":
        raise ValueError("RECOVERY_SYMPTOM_NOT_COVERED id=REQ-DONE-003")
    print("RECOVERY_OK REQ-DONE-003 FAIL->PASS; all other tests passed in every phase")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, ET.ParseError) as exc:
        print(f"VERIFY_ERROR {exc}", file=sys.stderr)
        sys.exit(1)
