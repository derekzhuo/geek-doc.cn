"""两个 runner 共用的测试清单、稳定哈希与调用约定。"""
import hashlib
import os
import subprocess
import sys
import time

PACKAGE_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FAKE_SIM = os.path.join(PACKAGE_ROOT, "fake_sim.py")
DEFAULT_TESTS = 48


def test_ids(n=DEFAULT_TESTS):
    return list(range(n))


def stable_bucket(test_id, workers):
    """按测试 ID 稳定哈希分片，同一 (id, workers) 永远落到同一 worker。"""
    digest = hashlib.sha256(f"regtest:{test_id}".encode()).hexdigest()
    return int(digest, 16) % workers


def run_one(test_id, out_dir):
    """以子进程方式跑假仿真器，返回 (test_id, returncode, wall_s)。"""
    t0 = time.time()
    proc = subprocess.run(
        [sys.executable, FAKE_SIM, "--test-id", str(test_id), "--out", out_dir],
        capture_output=True,
        text=True,
    )
    wall = time.time() - t0
    if proc.stdout:
        sys.stdout.write(proc.stdout)
    if proc.stderr:
        sys.stderr.write(proc.stderr)
    return test_id, proc.returncode, wall
