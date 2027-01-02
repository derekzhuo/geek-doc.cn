#!/usr/bin/env python3
"""GS-010 geek-gpio QOM register walk via qtest + QMP on geek_soc64.

Modes:
  red      : run against the pre-GS-010 QEMU (filler at 0x10e000); all reads 0,
             `-d unimp` lines recorded, prints GS010_GPIO_FAIL / RED_OK.
  green    : full DIR/DATA/PIN/MASK/PENDING walk, PLIC pending line-2 cross-check,
             QMP system_reset assertion, prints GS010_GPIO_PASS / GREEN_OK.
  boundary : invalid access-size (readb/writeb) and unmapped-register offset probe.

QEMU exits with code 66 via the SiFive Test finisher write 0x00425555 at 0x100000.
All paths in stdout are sanitized to $QEMU / $TMP / $HOME placeholders.
"""
import argparse
import json
import os
import re
import shlex
import socket
import subprocess
import sys
import tempfile
import time

GPIO_BASE = 0x10e000
DIR = 0x00
DATA = 0x04
PIN = 0x08
MASK = 0x0c
PENDING = 0x10
PLIC_PRIORITY2 = 0x10a008
PLIC_ENABLE_M = 0x10a020
PLIC_PENDING = 0x10a010
PLIC_CLAIM = 0x10b004
MSWI_MSIP = 0x10c000
FINISHER = 0x100000
FINISHER_EXIT66 = 0x00425555


class TestFailure(RuntimeError):
    pass


def wait_for_socket(path, proc, timeout=15.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            raise TestFailure(f"QEMU exited early ({proc.returncode}): {proc.stderr.read() or ''}")
        try:
            sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            sock.connect(path)
            return sock
        except OSError:
            time.sleep(0.02)
    raise TestFailure(f"timed out waiting for {path}")


class Qtest:
    def __init__(self, path, proc):
        self.sock = wait_for_socket(path, proc)
        self.sock.settimeout(10.0)
        self.file = self.sock.makefile("rwb", buffering=0)

    def cmd(self, command):
        self.file.write((command + "\n").encode())
        self.file.flush()
        line = self.file.readline().decode(errors="replace").strip()
        print(f"[qtest] {command} -> {line}")
        if line.startswith("FAIL") or line.startswith("ERR"):
            raise TestFailure(f"qtest failed: {command}: {line}")
        return line

    def readl(self, addr):
        return int(self.cmd(f"readl {addr:#x}").split()[1], 16)

    def writel(self, addr, value):
        self.cmd(f"writel {addr:#x} {value:#x}")


class Qmp:
    def __init__(self, path, proc):
        self.sock = wait_for_socket(path, proc)
        self.sock.settimeout(10.0)
        self.file = self.sock.makefile("rwb", buffering=0)
        self.file.readline()
        self.call("qmp_capabilities")

    def call(self, execute, arguments=None):
        msg = {"execute": execute}
        if arguments:
            msg["arguments"] = arguments
        self.file.write((json.dumps(msg) + "\n").encode())
        self.file.flush()
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            line = self.file.readline()
            if not line:
                raise TestFailure(f"QMP closed during {execute}")
            obj = json.loads(line)
            if "event" in obj:
                continue
            if "error" in obj:
                raise TestFailure(f"QMP {execute} failed: {obj['error']}")
            return obj.get("return", {})
        raise TestFailure(f"QMP {execute} timed out")


def sanitize(text, tmp, qemu):
    home = os.path.expanduser("~")
    text = text.replace(qemu, "$QEMU").replace(tmp, "$TMP")
    if home:
        text = text.replace(home, "$HOME")
    return text


def start_qemu(qemu, tmp, extra=None):
    qtest_path = os.path.join(tmp, "qtest.sock")
    qmp_path = os.path.join(tmp, "qmp.sock")
    log_path = os.path.join(tmp, "qemu.log")
    argv = [
        qemu, "-no-user-config", "-nodefaults",
        "-machine", "geek_soc64", "-m", "128M", "-accel", "tcg", "-S",
        "-display", "none", "-serial", "none", "-monitor", "none",
        "-bios", "none",
    ]
    if extra and "-d" in extra:
        argv.extend(extra)
    else:
        argv.extend(["-d", "unimp"])
        if extra:
            argv.extend(extra)
    argv.extend([
        "-D", log_path,
        "-qtest", f"unix:{qtest_path},server=on,wait=off",
        "-qmp", f"unix:{qmp_path},server=on,wait=off",
    ])
    safe = shlex.join(sanitize(a, tmp, qemu) for a in argv)
    print("$ " + safe)
    proc = subprocess.Popen(argv, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                            text=True, errors="replace")
    return proc, Qtest(qtest_path, proc), Qmp(qmp_path, proc)


def read_qemu_log(tmp):
    path = os.path.join(tmp, "qemu.log")
    if not os.path.exists(path):
        return ""
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


def unimp_lines(tmp):
    text = read_qemu_log(tmp)
    # 0x10e000 sits in MSWI's declared 16 KiB aperture (only msip+0x0 is
    # implemented), so red-test accesses log "aclint-swi: invalid read/write"
    # rather than "unimplemented device" from the filler.
    # QEMU's qemu_log() does not append newlines between consecutive calls,
    # so split by pattern rather than by line.
    return (re.findall(r"aclint-swi: invalid (?:read|write): [0-9a-f]{8}", text)
            + re.findall(r"[^\n]*unimplemented device[^\n]*", text))


def finish(proc, qtest, qemu, tmp):
    qtest.writel(FINISHER, FINISHER_EXIT66)
    out, err = proc.communicate(timeout=15)
    unimp = unimp_lines(tmp)
    print(f"[qemu] exit_code={proc.returncode}")
    print(f"[qemu] -d unimp lines: {len(unimp)}")
    for l in unimp[:4]:
        print("  unimp: " + sanitize(l.strip(), tmp, qemu))
    return proc.returncode, len(unimp)


def expect(name, got, want, checks):
    ok = got == want
    checks.append((name, got, want, ok))
    print(f"[{'PASS' if ok else 'FAIL'}] {name}: got={got:#x} want={want:#x}")
    if not ok:
        raise TestFailure(f"{name}: got={got:#x} want={want:#x}")


def run_red(qemu):
    with tempfile.TemporaryDirectory(prefix="gs010red-") as tmp:
        proc, q, qmp = start_qemu(qemu, tmp)
        regs = {}
        for name, off in [("DIR", DIR), ("DATA", DATA), ("PIN", PIN),
                          ("MASK", MASK), ("PENDING", PENDING)]:
            regs[name] = q.readl(GPIO_BASE + off)
        print(f"[red] initial: dir={regs['DIR']:#x} data={regs['DATA']:#x} "
              f"pin={regs['PIN']:#x} mask={regs['MASK']:#x} pending={regs['PENDING']:#x}")
        q.writel(GPIO_BASE + DIR, 0xff)
        q.writel(GPIO_BASE + DATA, 0x5a)
        q.writel(GPIO_BASE + PIN, 0x3c)
        q.writel(GPIO_BASE + MASK, 0x00)
        q.writel(GPIO_BASE + PENDING, 0xff)
        after = {}
        for name, off in [("DIR", DIR), ("DATA", DATA), ("PIN", PIN),
                          ("MASK", MASK), ("PENDING", PENDING)]:
            after[name] = q.readl(GPIO_BASE + off)
        print(f"[red] after writes: dir={after['DIR']:#x} data={after['DATA']:#x} "
              f"pin={after['PIN']:#x} mask={after['MASK']:#x} pending={after['PENDING']:#x}")
        plic_pend = q.readl(PLIC_PENDING)
        print(f"[red] PLIC pending={plic_pend:#x} (msip@0x10c000={q.readl(MSWI_MSIP):#x})")
        rc, unimp = finish(proc, q, qemu, tmp)
        all_zero = all(v == 0 for v in after.values()) and plic_pend == 0
        if all_zero and unimp >= 10:
            print("GS010_GPIO_FAIL no_device dir=0x0 data=0x0 pin=0x0 mask=0x0 pending=0x0")
            print(f"GS010_GPIO_RED_OK unimp={unimp} exit_code={rc}")
            return 0
        print("GS010_GPIO_RED_UNEXPECTED")
        return 1


def run_green(qemu):
    with tempfile.TemporaryDirectory(prefix="gs010grn-") as tmp:
        proc, q, qmp = start_qemu(qemu, tmp)
        checks = []
        print("== reset defaults ==")
        expect("reset:DIR", q.readl(GPIO_BASE + DIR), 0x00, checks)
        expect("reset:DATA", q.readl(GPIO_BASE + DATA), 0x00, checks)
        expect("reset:PIN", q.readl(GPIO_BASE + PIN), 0x00, checks)
        expect("reset:MASK", q.readl(GPIO_BASE + MASK), 0xff, checks)
        expect("reset:PENDING", q.readl(GPIO_BASE + PENDING), 0x00, checks)
        expect("reset:PLIC_pending", q.readl(PLIC_PENDING), 0x0, checks)

        print("== DIR modes ==")
        dir_modes = [0x00, 0xff, 0x0f, 0xf0, 0x55, 0xaa]
        for mode in dir_modes:
            q.writel(GPIO_BASE + DIR, mode)
            expect(f"DIR:0x{mode:02x}", q.readl(GPIO_BASE + DIR), mode, checks)

        print("== DATA output latch / input pin combination ==")
        q.writel(GPIO_BASE + PIN, 0x00)
        q.writel(GPIO_BASE + MASK, 0xff)
        q.writel(GPIO_BASE + DIR, 0x0f)
        q.writel(GPIO_BASE + DATA, 0x5a)
        expect("DATA:dir=0x0f,latch=0x5a,pin=0x00", q.readl(GPIO_BASE + DATA), 0x0a, checks)
        q.writel(GPIO_BASE + DIR, 0xf0)
        q.writel(GPIO_BASE + DATA, 0xa5)
        expect("DATA:dir=0xf0,latch=0xa5,pin=0x00", q.readl(GPIO_BASE + DATA), 0xa0, checks)
        q.writel(GPIO_BASE + PIN, 0x3c)
        expect("DATA:dir=0xf0,latch=0xa5,pin=0x3c", q.readl(GPIO_BASE + DATA), 0xac, checks)
        q.writel(GPIO_BASE + DIR, 0xff)
        q.writel(GPIO_BASE + DATA, 0x3c)
        expect("DATA:dir=0xff,latch=0x3c", q.readl(GPIO_BASE + DATA), 0x3c, checks)

        print("== PIN / MASK / PENDING combinations ==")
        # Enable PLIC source 2 for the geek-gpio IRQ output (priority 1,
        # enable_M bit 2). Without priority > 0, claim would return 0.
        q.writel(PLIC_PRIORITY2, 0x1)
        q.writel(PLIC_ENABLE_M, 0x4)
        expect("PLIC:cfg prio[2]", q.readl(PLIC_PRIORITY2), 0x1, checks)
        expect("PLIC:cfg enable_M", q.readl(PLIC_ENABLE_M), 0x4, checks)
        q.writel(GPIO_BASE + MASK, 0xff)
        q.writel(GPIO_BASE + PENDING, 0xff)
        q.writel(GPIO_BASE + DIR, 0x00)
        q.writel(GPIO_BASE + PIN, 0x55)
        expect("MASK:0xff,PIN:0x55 -> PENDING", q.readl(GPIO_BASE + PENDING), 0x00, checks)
        expect("MASK:0xff,PIN:0x55 -> PLIC_pending", q.readl(PLIC_PENDING), 0x0, checks)

        q.writel(GPIO_BASE + MASK, 0x00)
        q.writel(GPIO_BASE + PIN, 0xaa)
        expect("MASK:0x00,PIN:0xaa -> PENDING", q.readl(GPIO_BASE + PENDING), 0xff, checks)
        expect("MASK:0x00,PIN:0xaa -> PLIC_pending(irq2)", q.readl(PLIC_PENDING), 0x4, checks)

        # W1C clears sticky GPIO PENDING and lowers the IRQ line, but PLIC
        # pending is level-latched and still needs a claim read (GS-008).
        q.writel(GPIO_BASE + PENDING, 0x0f)
        expect("PENDING:W1C 0x0f", q.readl(GPIO_BASE + PENDING), 0xf0, checks)
        q.writel(GPIO_BASE + PENDING, 0xf0)
        expect("PENDING:W1C 0xf0", q.readl(GPIO_BASE + PENDING), 0x00, checks)
        expect("PENDING:W1C -> PLIC_pending latched", q.readl(PLIC_PENDING), 0x4, checks)
        def claim_complete(tag):
            got = q.readl(PLIC_CLAIM)
            expect(f"PLIC:claim {tag}", got, 0x2, checks)
            expect(f"PLIC:pending after claim {tag}", q.readl(PLIC_PENDING), 0x0, checks)
            q.writel(PLIC_CLAIM, 0x2)  # complete releases claimed[2]

        claim_complete("#1")

        q.writel(GPIO_BASE + MASK, 0x0f)
        q.writel(GPIO_BASE + PIN, 0x55)
        expect("MASK:0x0f,PIN:0x55 -> PENDING", q.readl(GPIO_BASE + PENDING), 0xf0, checks)
        expect("MASK:0x0f,PIN:0x55 -> PLIC_pending", q.readl(PLIC_PENDING), 0x4, checks)
        claim_complete("#2")

        q.writel(GPIO_BASE + PENDING, 0xff)
        q.writel(GPIO_BASE + MASK, 0x00)
        q.writel(GPIO_BASE + DIR, 0x0f)
        q.writel(GPIO_BASE + PIN, 0xf0)
        # Previous pin_in=0x55, DIR=0x0f => input bits 4..7 were 0x50;
        # new PIN=0xf0 => changed=(0xf0 ^ 0x50) & 0xf0 = 0xa0.
        expect("DIR:0x0f,MASK:0x00,PIN:0xf0 -> PENDING(0xf0^0x50)",
               q.readl(GPIO_BASE + PENDING), 0xa0, checks)
        expect("DATA:dir=0x0f,data=0x3c,pin=0xf0 -> 0x0c|0xf0",
               q.readl(GPIO_BASE + DATA), 0xfc, checks)
        expect("PLIC:pending after input-dir pin change", q.readl(PLIC_PENDING), 0x4, checks)
        claim_complete("#3")

        print("== QMP system_reset ==")
        qmp.call("system_reset")
        expect("reset:DIR", q.readl(GPIO_BASE + DIR), 0x00, checks)
        expect("reset:DATA", q.readl(GPIO_BASE + DATA), 0x00, checks)
        expect("reset:PIN", q.readl(GPIO_BASE + PIN), 0x00, checks)
        expect("reset:MASK", q.readl(GPIO_BASE + MASK), 0xff, checks)
        expect("reset:PENDING", q.readl(GPIO_BASE + PENDING), 0x00, checks)
        expect("reset:PLIC_pending", q.readl(PLIC_PENDING), 0x0, checks)
        expect("reset:MSWI_msip intact", q.readl(MSWI_MSIP), 0x0, checks)

        rc, unimp = finish(proc, q, qemu, tmp)
        passed = sum(1 for c in checks if c[3])
        mask_cases = sum(1 for c in checks
                         if any(k in c[0] for k in ("MASK", "PENDING", "PLIC")))
        print(f"GS010_GPIO_PASS checks={passed}/{len(checks)} dir_modes={len(dir_modes)} "
              f"data_cases=4 mask_pending_cases={mask_cases} reset_assert=7 "
              f"unimp={unimp} exit_code={rc}")
        if passed == len(checks) and rc == 66 and unimp == 0:
            print("GS010_GPIO_GREEN_OK")
            return 0
        print("GS010_GPIO_GREEN_FAIL")
        return 1


def run_boundary(qemu):
    with tempfile.TemporaryDirectory(prefix="gs010bnd-") as tmp:
        proc, q, qmp = start_qemu(qemu, tmp, ["-d", "unimp,guest_errors"])
        print("== out-of-register offset in 4 KiB aperture ==")
        print(f"[qtest] readl {GPIO_BASE + 0x100:#x} -> "
              f"0x{q.readl(GPIO_BASE + 0x100):x} (no register)")
        q.writel(GPIO_BASE + 0x100, 0x5a)
        print("== high bits above bit 7 ==")
        q.writel(GPIO_BASE + DIR, 0x1ff)
        print(f"[qtest] DIR after 0x1ff write = {q.readl(GPIO_BASE + DIR):#x}")
        print("== 1-byte access under qtest (valid.min_access_size=4) ==")
        print(f"[qtest] readb {GPIO_BASE + DIR:#x} -> {q.cmd(f'readb {GPIO_BASE + DIR:#x}')}")
        q.cmd(f"writeb {GPIO_BASE + DIR:#x} 0x1")
        print(f"[qtest] DIR after writeb = {q.readl(GPIO_BASE + DIR):#x}")
        q.writel(GPIO_BASE + MASK, 0xff)
        print(f"[qtest] MASK after writeb = {q.readl(GPIO_BASE + MASK):#x}")
        q.writel(FINISHER, FINISHER_EXIT66)
        proc.communicate(timeout=15)
        print(f"[qemu] exit_code={proc.returncode}")
        log = read_qemu_log(tmp)
        notes = re.findall(r"geek-gpio: [^\n]*", log)
        print(f"[qemu] guest-error notes: {len(notes)}")
        for n in notes[:8]:
            print("  " + sanitize(n.strip(), tmp, qemu))
        print("GS010_GPIO_BOUNDARY_OK")
        return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--qemu", required=True)
    ap.add_argument("--mode", choices=["red", "green", "boundary", "all"], default="all")
    args = ap.parse_args()
    qemu = os.path.abspath(args.qemu)
    modes = ["red", "green"] if args.mode == "all" else [args.mode]
    rc = 0
    for m in modes:
        print(f"\n$ python3 run_gpio.py --qemu \"$QEMU\" --mode {m}\n")
        if m == "red":
            rc |= run_red(qemu)
        elif m == "green":
            rc |= run_green(qemu)
        else:
            rc |= run_boundary(qemu)
        if rc:
            break
    if args.mode == "all" and rc == 0:
        print("\nGS010_GPIO_ALL_OK")
    return rc


if __name__ == "__main__":
    sys.exit(main())
