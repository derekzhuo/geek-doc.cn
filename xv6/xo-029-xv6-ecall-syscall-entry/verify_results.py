#!/usr/bin/env python3
"""Offline checks for the XO029 ecall syscall-entry GDB experiment."""

import re
import sys
from pathlib import Path

COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
ECALL = {"getpid": "0x35e", "write": "0x2fe", "open": "0x31e", "close": "0x306"}
SYSNO = {"getpid": 11, "write": 16, "open": 15, "close": 21}
ORDER = ["getpid", "write", "open", "close"]
USER_SATP = "0x8000000000087f25"
TRAMP = "0x3ffffff000"

checks = 0
failures = []


def check(cond, msg):
    global checks
    checks += 1
    if not cond:
        failures.append(msg)


def split_checks(text):
    parts = re.split(r"\n=== CHECK (\d+): [^\n]* ===\n", text)
    blocks = {}
    order = []
    for i in range(1, len(parts), 2):
        num = int(parts[i])
        blocks[num] = parts[i + 1]
        order.append(num)
    return blocks, order


def parse_regs(block):
    regs = {}
    for line in block.splitlines():
        m = re.match(r"^(\w+)\s+(0x[0-9a-f]+)\s+(-?\d+)$", line)
        if m:
            regs[m.group(1)] = (m.group(2), int(m.group(3)))
    m = re.search(r"^pc\s+(0x[0-9a-f]+)", block, re.M)
    if m:
        regs["pc"] = (m.group(1), 0)
    return regs


def parse_prints(block):
    vals = []
    for line in block.splitlines():
        m = re.match(r"^\$\d+ = (0x[0-9a-f]+|-?\d+)$", line)
        if m:
            vals.append(int(m.group(1), 16) if m.group(1).startswith("0x") else int(m.group(1)))
    return vals


def main():
    res = Path(sys.argv[1] if len(sys.argv) > 1 else "results")
    check(res.is_dir(), "missing results dir %s" % res)

    env = (res / "environment.log").read_text()
    for needle in [
        "XO029_ENV_BEGIN", "XO029_ENV_END", "source_commit=" + COMMIT,
        "image=geek-eda:xv6", "platform=linux/amd64",
        "image_id=sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c",
        "opt_xv6_git_diff_exit=0", "opt_xv6_status_empty=1",
    ]:
        check(needle in env, "environment.log missing %r" % needle)
    check("QEMU emulator version 8.2.2" in env, "qemu version 8.2.2")
    check("riscv64-unknown-elf-gcc (13.2.0" in env, "gcc version line")
    check("gdb-multiarch=GNU gdb (Ubuntu 15.1" in env, "gdb version line")

    check((res / "commit.txt").read_text().strip() == COMMIT, "commit.txt mismatch")

    rc = dict(line.split("=", 1) for line in (res / "restore-check.txt").read_text().splitlines() if "=" in line)
    for key in ["opt_before_diff_exit", "opt_after_diff_exit", "src_before_diff_exit", "src_after_diff_exit"]:
        check(rc.get(key) == "0", "restore-check %s=%s" % (key, rc.get(key)))
    for key in ["opt_before_status_empty", "opt_after_status_empty", "src_before_status_empty", "src_after_status_empty"]:
        check(rc.get(key) == "1", "restore-check %s=%s" % (key, rc.get(key)))
    check((res / "upstream-before.diff").stat().st_size == 0, "upstream-before.diff not empty")
    check((res / "upstream-after.diff").stat().st_size == 0, "upstream-after.diff not empty")

    snap = (res / "source-snapshot.txt").read_text()
    for needle in [
        "patch_sha256=", "ecallprobe_c_sha256=",
        "getpid_ecall=0x35e", "write_ecall=0x2fe", "open_ecall=0x31e", "close_ecall=0x306",
        "_ecallprobe", "break *0x35e", "break *0x2fe", "break *0x31e", "break *0x306",
    ]:
        check(needle in snap, "source-snapshot missing %r" % needle)
    check(re.search(r"patch_sha256=[0-9a-f]{64}", snap) is not None, "patch sha256 format")
    check(re.search(r"ecallprobe_c_sha256=[0-9a-f]{64}", snap) is not None, "probe sha256 format")
    check("make clean" not in snap, "source-snapshot leaked build log")

    serial = (res / "serial-run1.log").read_text()
    for needle in ["xv6 kernel is booting", "init: starting sh", "$ ecallprobe", "XO029\n"]:
        check(needle in serial, "serial-run1.log missing %r" % needle)
    check(serial.count("$ ") >= 2 and serial.rstrip().endswith("$"), "serial-run1.log shell prompt count")

    log = (res / "run1.log").read_text()
    check(log.startswith("$ gdb-multiarch -q -x gdb-ecall.gdb"), "run1.log command header")
    check("gdb_rc=0" in log, "gdb_rc=0 missing")
    check(re.search(r"Cannot access memory|No symbol|Attempt to use a type|Error in tested|Error in sourced", log) is None,
          "run1.log contains a GDB error")
    blocks, order = split_checks(log)
    check(order == list(range(13)), "CHECK order mismatch: %s" % order)

    c0 = blocks.get(0, "")
    r0 = parse_regs(c0)
    check("scheduler" in c0, "CHECK 0 not at scheduler")
    check(r0.get("satp", ("", 0))[0] == "0x8000000000087fff", "CHECK 0 kernel satp")
    check(r0.get("stvec", ("", 0))[0] == "0x80005570", "CHECK 0 kernelvec stvec")

    prev_trap = None
    for k, name in enumerate(ORDER):
        n_ecall = 1 + k * 3
        n_vec = n_ecall + 1
        n_sys = n_ecall + 2
        ce = blocks.get(n_ecall, "")
        cv = blocks.get(n_vec, "")
        cs = blocks.get(n_sys, "")
        re_ = parse_regs(ce)
        rv = parse_regs(cv)
        check(re_.get("pc", ("", 0))[0] == ECALL[name], "%s: ecall pc %s" % (name, re_.get("pc")))
        check("=> %s:\tecall" % ECALL[name] in ce, "%s: ecall instruction text" % name)
        check(re_.get("a7", ("", 0))[1] == SYSNO[name], "%s: a7 %s" % (name, re_.get("a7")))
        check("satp" in re_ and re_["satp"][0] == USER_SATP, "%s: user satp before trap" % name)
        if prev_trap:
            check(re_.get("sepc", ("", 0))[0] == prev_trap, "%s: stale sepc %s" % (name, re_.get("sepc")))

        check(rv.get("pc", ("", 0))[0] == TRAMP, "%s: uservec pc %s" % (name, rv.get("pc")))
        check(rv.get("sepc", ("", 0))[0] == ECALL[name], "%s: trap sepc %s" % (name, rv.get("sepc")))
        check(rv.get("scause", ("", 0))[0] == "0x8", "%s: trap scause %s" % (name, rv.get("scause")))
        check(rv.get("stval", ("", 0))[0] == "0x0", "%s: trap stval %s" % (name, rv.get("stval")))
        check(rv.get("stvec", ("", 0))[0] == TRAMP, "%s: trap stvec %s" % (name, rv.get("stvec")))
        check(rv.get("satp", ("", 0))[0] == USER_SATP, "%s: trap satp %s" % (name, rv.get("satp")))
        check((int(rv["sstatus"][0], 16) & 0x100) == 0, "%s: SPP not from U" % name)
        for reg in ["a0", "a1", "a2", "a3", "a4", "a5", "a7"]:
            check(re_.get(reg) == rv.get(reg), "%s: %s changed across ecall %s -> %s" % (name, reg, re_.get(reg), rv.get(reg)))

        check("pid=3 name=ecallprobe" in cs, "%s: proc identity in syscall()" % name)
        vals = parse_prints(cs)
        check(len(vals) == 5, "%s: expected 5 trapframe prints got %d" % (name, len(vals)))
        if len(vals) == 5:
            epc, a7, a0, a1, a2 = vals
            ec = int(ECALL[name], 16)
            check(epc == ec + 4, "%s: trapframe epc 0x%x != ecall+4" % (name, epc))
            check(a7 == SYSNO[name], "%s: trapframe a7 %d" % (name, a7))
            check(a0 == re_["a0"][1], "%s: trapframe a0 != before a0" % name)
            check(a1 == re_["a1"][1], "%s: trapframe a1 != before a1" % name)
            check(a2 == re_["a2"][1], "%s: trapframe a2 != before a2" % name)
            prev_trap = hex(ec + 4)

    c4 = blocks.get(4, "")
    check("a0             0x1" in c4 and "a2             0x6" in c4, "write: a0=1 a2=6")
    check('0x8c0:\t"XO029\\n"' in c4 or '"XO029\\n"' in c4, "write: buffer string")
    check(re.search(r"a1\s+0x[0-9a-f]+\s+2240", c4) is not None, "write: a1 pointer 0x8c0")
    c7 = blocks.get(7, "")
    check('"xo029tmp"' in c7, "open: path string")
    check(re.search(r"a1\s+0x202\s+514", c7) is not None, "open: flags 0x202")
    c10 = blocks.get(10, "")
    check(re.search(r"a0\s+0x3\s+3", c10) is not None, "close: fd 3")

    for bp_line, name in [("Breakpoint 2, 0x000000000000035e", "getpid"),
                          ("Breakpoint 3, 0x00000000000002fe", "write"),
                          ("Breakpoint 4, 0x000000000000031e", "open"),
                          ("Breakpoint 5, 0x0000000000000306", "close")]:
        check(bp_line in log, "missing breakpoint hit %s" % name)

    if failures:
        for f in failures:
            print("FAIL: " + f)
        print("%d of %d checks failed" % (len(failures), checks))
        return 1
    print("ALL %d CHECKS PASSED" % checks)
    return 0


if __name__ == "__main__":
    sys.exit(main())
