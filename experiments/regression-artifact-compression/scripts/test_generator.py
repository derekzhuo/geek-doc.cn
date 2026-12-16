#!/usr/bin/env python3
"""用小规模输入验证生成器可重建，且两次运行的字节和哈希一致。"""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GENERATOR = ROOT / "scripts" / "generate_samples.py"


def generate(base: Path, name: str) -> dict:
    work = base / name
    manifest = base / f"{name}.json"
    subprocess.run([
        sys.executable, str(GENERATOR),
        "--work", str(work), "--manifest", str(manifest),
        "--log-lines", "128", "--binary-records", "256",
    ], check=True, stdout=subprocess.DEVNULL)
    return json.loads(manifest.read_text(encoding="utf-8"))


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="compression-generator-test.") as temporary:
        base = Path(temporary)
        first = generate(base, "first")
        second = generate(base, "second")
        assert first["samples"] == second["samples"], "generated samples differ between runs"
        assert len(first["samples"]) == 3
        for sample in first["samples"]:
            assert sample["bytes"] > 0
            assert len(sample["sha256"]) == 64
            path = base / "first" / sample["filename"]
            assert path.stat().st_size == sample["bytes"]
    print("GENERATOR TEST ALL-OK groups=3 repeated_runs=identical")


if __name__ == "__main__":
    main()
