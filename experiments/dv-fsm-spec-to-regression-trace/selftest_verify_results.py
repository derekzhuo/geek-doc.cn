import json
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

SOURCE = Path(__file__).resolve().parent
INPUT_FILES = ["requirements.json", "test_controller.py", "verify_results.py"]


def copy_fixture(destination):
    for name in INPUT_FILES:
        shutil.copy2(SOURCE / name, destination / name)
    shutil.copytree(SOURCE / "results", destination / "results")


def requirement_case(root, requirement_id):
    for case in root.iter("testcase"):
        if f"[{requirement_id}]" in case.attrib.get("name", ""):
            return case
    raise ValueError(f"missing fixture case {requirement_id}")


def mutate_swapped_mapping(root):
    path = root / "requirements.json"
    spec = json.loads(path.read_text(encoding="utf-8"))
    by_id = {item["id"]: item for item in spec["requirements"]}
    first = by_id["REQ-RESET-001"]
    second = by_id["REQ-START-002"]
    first["cocotb_test"], second["cocotb_test"] = second["cocotb_test"], first["cocotb_test"]
    path.write_text(json.dumps(spec, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def mutate_skipped_case(root):
    path = root / "results" / "baseline.xml"
    tree = ET.parse(path)
    root = tree.getroot()
    suite = root if root.tag == "testsuite" else root.find("testsuite")
    requirement_case(suite, "REQ-START-002").append(ET.Element("skipped", {"message": "selftest"}))
    suite.set("skipped", "1")
    tree.write(path, encoding="utf-8", xml_declaration=True)


def mutate_skipped_count(root):
    path = root / "results" / "baseline.xml"
    tree = ET.parse(path)
    requirement_case(tree.getroot(), "REQ-START-002").append(
        ET.Element("skipped", {"message": "selftest"})
    )
    tree.write(path, encoding="utf-8", xml_declaration=True)


def run_mutant(name, mutation, expected_diagnostic):
    with tempfile.TemporaryDirectory(prefix=f"dv052-{name}-") as temporary:
        root = Path(temporary)
        copy_fixture(root)
        mutation(root)
        completed = subprocess.run(
            [sys.executable, str(root / "verify_results.py")],
            cwd=root,
            text=True,
            capture_output=True,
            check=False,
        )
        output = completed.stdout + completed.stderr
        diagnostic = next((line for line in output.splitlines() if expected_diagnostic in line), "missing")
        print(f"SELFTEST_MUTANT name={name} exit={completed.returncode} diagnostic={diagnostic}")
        if completed.returncode == 0:
            raise ValueError(f"MUTANT_ACCEPTED name={name}")
        if expected_diagnostic not in output:
            raise ValueError(f"WRONG_DIAGNOSTIC name={name} expected={expected_diagnostic} output={output}")


def main():
    run_mutant("swapped_mapping", mutate_swapped_mapping, "ACTUAL_TEST_MISMATCH")
    run_mutant("skipped_case", mutate_skipped_case, "PYTEST_SKIPPED_CASE")
    run_mutant("skipped_count", mutate_skipped_count, "XML_SKIPPED_COUNT_MISMATCH")
    print("SELFTEST_OK rejected=3 accepted=0 expected_diagnostics=3")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, ET.ParseError) as exc:
        print(f"SELFTEST_ERROR {exc}", file=sys.stderr)
        sys.exit(1)
