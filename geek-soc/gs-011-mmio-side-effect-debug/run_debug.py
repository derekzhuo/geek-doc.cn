#!/usr/bin/env python3
"""GS-011 MMIO callback side effects and realize/error propagation on geek_soc64.

Modes:
  illegal     : `-d unimp,guest_errors` on hole / out-of-window / invalid-offset /
                legal geek-gpio accesses, with line-numbered QEMU log attribution.
  bad-property: real QOM unknown-property and realize error_setg propagation from
                the bad patch, contrasted with a clean startup of the good binary.
  side-effect : qtest before/after assertions for PENDING (W1C, read-no-clear),
                MASK (IRQ assertion), DIR/DATA (pin combination), and the new
                IRQ_STATUS (read-to-clear, RTC) register.
  all         : illegal + bad-property + side-effect.

QEMU exits with code 66 via the SiFive Test finisher write 0x00425555 at 0x100000.
All paths in stdout are sanitized to $QEMU / $QEMU_BAD / $TMP / $HOME placeholders.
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
IRQ_STATUS = 0x14
PLIC_PRIORITY2 = 0x10a008
PLIC_ENABLE_M = 0x10a020
PLIC_PENDING = 0x10a010
PLIC_CLAIM = 0x10b004
MSWI_MSIP = 0x10c000
FINISHER = 0x100000
FINISHER_EXIT66 = 0x00425555

LOG_PREFIX = re.compile(
    r"(?:geek-soc64\.mmio-window-filler|aclint-swi|aclint-mtimer|geek-gpio): "
)


class TestFailure(RuntimeError):
    pass


def sanitize(text, tmp, qemu, qemu_bad=None):
    home = os.path.expanduser("~")
    text = text.replace(qemu, "$QEMU")
    if qemu_bad:
        text = text.replace(qemu_bad, "$QEMU_BAD")
    text = text.replace(tmp, "$TMP")
    if home:
        text = text.replace(home, "$HOME")
    return text


def wait_for_socket(path, proc, timeout=15.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            raise TestFailure(
                f"QEMU exited early ({proc.returncode}): {proc.stderr.read() or ''}"
            )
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


def read_log_lines(log_path):
    """QEMU qemu_log_mask() does not insert newlines between adjacent calls;
    split at known message prefixes so each log record gets its own line number."""
    if not os.path.exists(log_path):
        return []
    raw = open(log_path, encoding="utf-8", errors="replace").read()
    raw = LOG_PREFIX.sub(lambda m: "\n" + m.group(0), raw)
    return [l.strip() for l in raw.split("\n") if l.strip()]


def log_delta(log_path, start_count):
    lines = read_log_lines(log_path)
    new = lines[start_count:]
    for i, text in enumerate(new, start=start_count + 1):
        print(f"[qemu-log L{i}] {text}")
    return len(lines), new


def start_qemu(qemu, tmp, extra=None, qemu_bad=None):
    qtest_path = os.path.join(tmp, "qtest.sock")
    qmp_path = os.path.join(tmp, "qmp.sock")
    log_path = os.path.join(tmp, "qemu.log")
    argv = [
        qemu, "-no-user-config", "-nodefaults",
        "-machine", "geek_soc64", "-m", "128M", "-accel", "tcg", "-S",
        "-display", "none", "-serial", "none", "-monitor", "none",
        "-bios", "none",
    ]
    argv.extend(extra or ["-d", "unimp,guest_errors"])
    argv.extend([
        "-D", log_path,
        "-qtest", f"unix:{qtest_path},server=on,wait=off",
        "-qmp", f"unix:{qmp_path},server=on,wait=off",
    ])
    print("$ " + shlex.join(sanitize(a, tmp, qemu, qemu_bad) for a in argv))
    proc = subprocess.Popen(
        argv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        text=True, errors="replace",
    )
    return proc, Qtest(qtest_path, proc), Qmp(qmp_path, proc), log_path


def finish(proc, q, qemu, tmp, qemu_bad=None):
    q.writel(FINISHER, FINISHER_EXIT66)
    proc.communicate(timeout=15)
    print(f"[qemu] exit_code={proc.returncode}")
    return proc.returncode


def expect(name, got, want, checks):
    ok = got == want
    checks.append((name, got, want, ok))
    print(f"[{'PASS' if ok else 'FAIL'}] {name}: got={got:#x} want={want:#x}")
    if not ok:
        raise TestFailure(f"{name}: got={got:#x} want={want:#x}")
    return ok


def expect_log(tag, lines, needle):
    if not any(needle in l for l in lines):
        raise TestFailure(f"{tag}: expected log containing {needle!r}, got {lines}")
    print(f"[PASS] {tag}: matched {needle!r}")


def expect_silent(tag, lines):
    if lines:
        raise TestFailure(f"{tag}: expected zero log lines, got {lines}")
    print(f"[PASS] {tag}: zero -d unimp/guest_errors lines")


def run_illegal(qemu):
    with tempfile.TemporaryDirectory(prefix="gs011ill-") as tmp:
        proc, q, qmp, log_path = start_qemu(qemu, tmp)
        n = 0
        print("== A. legal geek-gpio registers (no error path) ==")
        n, delta = log_delta(log_path, n)
        expect_silent("legal:initial", delta)
        expect("legal:DIR default", q.readl(GPIO_BASE + DIR), 0x00, [])
        n, delta = log_delta(log_path, n)
        expect_silent("legal:read DIR", delta)
        q.writel(GPIO_BASE + DIR, 0x0f)
        n, delta = log_delta(log_path, n)
        expect_silent("legal:write DIR 0x0f", delta)
        expect("legal:DIR readback", q.readl(GPIO_BASE + DIR), 0x0f, [])
        n, delta = log_delta(log_path, n)
        expect_silent("legal:readback DIR", delta)

        print("== B. hole inside 64 KiB window: MSWI unimplemented tail 0x10f000 ==")
        expect("hole:read 0x10f000", q.readl(0x10f000), 0x00, [])
        n, delta = log_delta(log_path, n)
        expect_log("hole:read 0x10f000", delta, "aclint-swi: invalid read: 00003000")
        q.writel(0x10f000, 0x5a)
        n, delta = log_delta(log_path, n)
        expect_log("hole:write 0x10f000", delta, "aclint-swi: invalid write: 00003000")

        print("== C. hole covered by priority-0 filler: 0x101000 (no -serial) ==")
        expect("filler:read 0x101000", q.readl(0x101000), 0x00, [])
        n, delta = log_delta(log_path, n)
        expect_log("filler:read 0x101000", delta,
                   "geek-soc64.mmio-window-filler: unimplemented device read")
        q.writel(0x101000, 0x5a)
        n, delta = log_delta(log_path, n)
        expect_log("filler:write 0x101000", delta,
                   "geek-soc64.mmio-window-filler: unimplemented device write")

        print("== D. unmapped register offset in geek-gpio aperture: 0x10e100 ==")
        expect("offset:read 0x10e100", q.readl(GPIO_BASE + 0x100), 0x00, [])
        n, delta = log_delta(log_path, n)
        expect_log("offset:read 0x10e100", delta, "geek-gpio: invalid read offset 100")
        q.writel(GPIO_BASE + 0x100, 0x5a)
        n, delta = log_delta(log_path, n)
        expect_log("offset:write 0x10e100", delta, "geek-gpio: invalid write offset 100")

        print("== E. guest error: ignored high bits above bit 7 ==")
        q.writel(GPIO_BASE + DIR, 0x1ff)
        n, delta = log_delta(log_path, n)
        expect_log("highbits:write 0x1ff", delta,
                   "geek-gpio: ignored high bits in write 0x1ff")
        expect("highbits:DIR masked", q.readl(GPIO_BASE + DIR), 0xff, [])

        print("== F. beyond 64 KiB window: 0x110000 (silent decode error) ==")
        expect("oob:read 0x110000", q.readl(0x110000), 0x00, [])
        n, delta = log_delta(log_path, n)
        expect_silent("oob:read 0x110000", delta)
        q.writel(0x110000, 0x5a)
        n, delta = log_delta(log_path, n)
        expect_silent("oob:write 0x110000", delta)

        rc = finish(proc, q, qemu, tmp)
        all_lines = read_log_lines(log_path)
        print(f"[qemu] total -d unimp/guest_errors records: {len(all_lines)}")
        if rc != 66:
            raise TestFailure(f"illegal: exit_code={rc} want 66")
        print("GS011_ILLEGAL_OK")
        return 0


def run_good_startup(qemu, tmp):
    """Control case: the main-patched binary boots geek_soc64 cleanly."""
    argv = [
        qemu, "-no-user-config", "-nodefaults", "-machine", "geek_soc64",
        "-m", "128M", "-accel", "tcg", "-S",
        "-display", "none", "-serial", "none", "-monitor", "none",
        "-bios", "none", "-qmp", f"unix:{os.path.join(tmp, 'ctl.sock')},server=on,wait=off",
    ]
    print("$ " + shlex.join(sanitize(a, tmp, qemu) for a in argv))
    proc = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            text=True, errors="replace")
    Qmp(os.path.join(tmp, "ctl.sock"), proc).call("quit")
    out, err = proc.communicate(timeout=10)
    print(f"[qemu-good] exit_code={proc.returncode} stderr_bytes={len(err)}")
    if proc.returncode != 0 or err.strip():
        raise TestFailure(f"good startup failed: rc={proc.returncode} err={err}")
    print("[PASS] good: main patch keeps geek_soc64 bootable")
    return 0


def run_bad_case(qemu_bad, tmp, label, extra_env=None):
    qmp_path = os.path.join(tmp, f"bad_{label}.sock")
    argv = [
        qemu_bad, "-no-user-config", "-nodefaults", "-machine", "geek_soc64",
        "-m", "128M", "-accel", "tcg", "-S",
        "-display", "none", "-serial", "none", "-monitor", "none",
        "-bios", "none", "-qmp", f"unix:{qmp_path},server=on,wait=off",
    ]
    env = os.environ.copy()
    if extra_env:
        env.update(extra_env)
        print("$ " + " ".join(f"{k}={v}" for k, v in extra_env.items()) + " "
              + shlex.join(sanitize(a, tmp, qemu_bad, qemu_bad) for a in argv))
    else:
        print("$ " + shlex.join(sanitize(a, tmp, qemu_bad, qemu_bad) for a in argv))
    proc = subprocess.run(argv, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          text=True, errors="replace", env=env, timeout=20)
    err = sanitize(proc.stderr, tmp, qemu_bad, qemu_bad)
    for i, line in enumerate(err.strip().split("\n"), 1):
        if line:
            print(f"[qemu-stderr L{i}] {line}")
    print(f"[qemu-bad] exit_code={proc.returncode}")
    return proc.returncode, err


def run_bad_property(qemu, qemu_bad):
    with tempfile.TemporaryDirectory(prefix="gs011bad-") as tmp:
        print("== control: main-patched QEMU boots cleanly ==")
        run_good_startup(qemu, tmp)

        print("== bad case 1: unknown QOM property before realize ==")
        rc1, err1 = run_bad_case(qemu_bad, tmp, "prop",
                                 {"GEEK_GPIO_INJECT_UNKNOWN_PROP": "1"})
        expect_log("bad:unknown property", err1.strip().split("\n"),
                   "Property 'geek-gpio.no-such-prop' not found")
        if rc1 not in (-6, 134):
            raise TestFailure(f"bad prop: exit_code={rc1} want -6 (error_abort/SIGABRT)")

        print("== bad case 2: realize error_setg propagated via error_fatal ==")
        rc2, err2 = run_bad_case(qemu_bad, tmp, "realize")
        expect_log("bad:realize error_setg", err2.strip().split("\n"),
                   "geek-gpio: invalid init-mode 7 (expected 0..2)")
        if rc2 != 1:
            raise TestFailure(f"bad realize: exit_code={rc2} want 1")
        print("GS011_BAD_PROPERTY_OK")
        return 0


def run_side_effect(qemu):
    with tempfile.TemporaryDirectory(prefix="gs011eff-") as tmp:
        proc, q, qmp, log_path = start_qemu(qemu, tmp)
        checks = []
        n = 0

        print("== 1. DIR/DATA combination and read-no-side-effect ==")
        q.writel(GPIO_BASE + MASK, 0xff)
        q.writel(GPIO_BASE + PIN, 0x00)
        q.writel(GPIO_BASE + DIR, 0x0f)
        q.writel(GPIO_BASE + DATA, 0x5a)
        expect("DATA:dir=0x0f,latch=0x5a,pin=0x00", q.readl(GPIO_BASE + DATA), 0x0a, checks)
        expect("DATA:second read unchanged", q.readl(GPIO_BASE + DATA), 0x0a, checks)
        q.writel(GPIO_BASE + DIR, 0xf0)
        q.writel(GPIO_BASE + DATA, 0xa5)
        expect("DATA:dir=0xf0,latch=0xa5,pin=0x00", q.readl(GPIO_BASE + DATA), 0xa0, checks)
        q.writel(GPIO_BASE + PIN, 0x3c)
        expect("DATA:dir=0xf0,latch=0xa5,pin=0x3c", q.readl(GPIO_BASE + DATA), 0xac, checks)
        q.writel(GPIO_BASE + DIR, 0xff)
        q.writel(GPIO_BASE + DATA, 0x3c)
        expect("DATA:dir=0xff,latch=0x3c", q.readl(GPIO_BASE + DATA), 0x3c, checks)
        n, delta = log_delta(log_path, n)
        expect_silent("DATA/DIR:no guest errors", delta)

        print("== 2. PENDING read does not auto-clear; W1C write 1 clears ==")
        q.writel(PLIC_PRIORITY2, 0x1)
        q.writel(PLIC_ENABLE_M, 0x4)
        q.writel(GPIO_BASE + MASK, 0xff)
        q.writel(GPIO_BASE + PENDING, 0xff)
        q.writel(GPIO_BASE + DIR, 0x00)
        q.writel(GPIO_BASE + PIN, 0x00)
        # Section 1 changed PIN to 0x3c under MASK=0xff: IRQ_STATUS still latched it.
        expect("IRQ_STATUS:raw change 0x3c under MASK=0xff",
               q.readl(GPIO_BASE + IRQ_STATUS), 0x3c, checks)
        expect("IRQ_STATUS:read-to-clear to 0x00",
               q.readl(GPIO_BASE + IRQ_STATUS), 0x00, checks)
        q.writel(GPIO_BASE + MASK, 0x00)
        q.writel(GPIO_BASE + PIN, 0x55)
        expect("PENDING:MASK=0x00,PIN=0x00->0x55",
               q.readl(GPIO_BASE + PENDING), 0x55, checks)
        expect("PENDING:read#1 still 0x55 (no auto-clear)",
               q.readl(GPIO_BASE + PENDING), 0x55, checks)
        expect("PENDING:read#2 still 0x55 (no auto-clear)",
               q.readl(GPIO_BASE + PENDING), 0x55, checks)
        expect("PLIC:pending latched 0x4", q.readl(PLIC_PENDING), 0x4, checks)
        q.writel(GPIO_BASE + PENDING, 0x0f)
        expect("PENDING:W1C 0x0f -> 0x50", q.readl(GPIO_BASE + PENDING), 0x50, checks)
        q.writel(GPIO_BASE + PENDING, 0x00)
        expect("PENDING:W1C 0x00 leaves 0x50", q.readl(GPIO_BASE + PENDING), 0x50, checks)
        q.writel(GPIO_BASE + PENDING, 0x50)
        expect("PENDING:W1C 0x50 -> 0x00", q.readl(GPIO_BASE + PENDING), 0x00, checks)
        expect("PLIC:pending still latched 0x4", q.readl(PLIC_PENDING), 0x4, checks)
        expect("PLIC:claim #1", q.readl(PLIC_CLAIM), 0x2, checks)
        q.writel(PLIC_CLAIM, 0x2)

        print("== 3. MASK write gates subsequent IRQ assertion ==")
        q.writel(GPIO_BASE + MASK, 0xff)
        q.writel(GPIO_BASE + PENDING, 0xff)
        q.writel(GPIO_BASE + PIN, 0x00)
        expect("IRQ_STATUS:0x55->0x00 change before MASK cases",
               q.readl(GPIO_BASE + IRQ_STATUS), 0x55, checks)
        expect("IRQ_STATUS:clear before MASK cases",
               q.readl(GPIO_BASE + IRQ_STATUS), 0x00, checks)
        q.writel(GPIO_BASE + PIN, 0x55)
        expect("MASK=0xff:PENDING stays 0x00", q.readl(GPIO_BASE + PENDING), 0x00, checks)
        expect("MASK=0xff:PLIC pending=0x0", q.readl(PLIC_PENDING), 0x0, checks)
        expect("MASK=0xff:IRQ_STATUS still records raw 0x55",
               q.readl(GPIO_BASE + IRQ_STATUS), 0x55, checks)
        q.writel(GPIO_BASE + MASK, 0x00)
        q.writel(GPIO_BASE + PIN, 0xaa)
        expect("MASK=0x00:PIN=0xaa -> PENDING=0xff",
               q.readl(GPIO_BASE + PENDING), 0xff, checks)
        expect("MASK=0x00:PLIC pending=0x4", q.readl(PLIC_PENDING), 0x4, checks)
        expect("IRQ_STATUS:changed 0xff", q.readl(GPIO_BASE + IRQ_STATUS), 0xff, checks)
        expect("PLIC:claim #2", q.readl(PLIC_CLAIM), 0x2, checks)
        q.writel(PLIC_CLAIM, 0x2)
        q.writel(GPIO_BASE + PENDING, 0xff)
        q.writel(GPIO_BASE + MASK, 0x0f)
        q.writel(GPIO_BASE + PIN, 0x55)
        expect("MASK=0x0f:PIN=0x55 -> PENDING=0xf0",
               q.readl(GPIO_BASE + PENDING), 0xf0, checks)
        expect("MASK=0x0f:PLIC pending=0x4", q.readl(PLIC_PENDING), 0x4, checks)
        expect("PLIC:claim #3", q.readl(PLIC_CLAIM), 0x2, checks)
        q.writel(PLIC_CLAIM, 0x2)
        expect("IRQ_STATUS:0xaa->0x55 change latch (0xff)",
               q.readl(GPIO_BASE + IRQ_STATUS), 0xff, checks)

        print("== 4. IRQ_STATUS read-to-clear (RTC) side effect ==")
        q.writel(GPIO_BASE + MASK, 0xff)
        q.writel(GPIO_BASE + PENDING, 0xff)
        expect("RTC:read#1 returns 0x00", q.readl(GPIO_BASE + IRQ_STATUS), 0x00, checks)
        q.writel(GPIO_BASE + PIN, 0x00)
        expect("RTC:PIN=0x00 -> IRQ_STATUS=0x55",
               q.readl(GPIO_BASE + IRQ_STATUS), 0x55, checks)
        expect("RTC:next read immediately 0x00",
               q.readl(GPIO_BASE + IRQ_STATUS), 0x00, checks)
        q.writel(GPIO_BASE + PIN, 0xff)
        expect("RTC:PIN=0xff -> IRQ_STATUS=0xff",
               q.readl(GPIO_BASE + IRQ_STATUS), 0xff, checks)
        q.writel(GPIO_BASE + IRQ_STATUS, 0x00)
        expect("RTC:write ignored, read returns 0x00",
               q.readl(GPIO_BASE + IRQ_STATUS), 0x00, checks)
        n, delta = log_delta(log_path, n)
        expect_log("RTC:write ignored logged", delta,
                   "geek-gpio: IRQ_STATUS is read-to-clear, write ignored")
        if len(delta) != 1:
            raise TestFailure(f"RTC: expected exactly 1 guest error, got {len(delta)}")

        print("== 5. QMP system_reset ==")
        qmp.call("system_reset")
        for name, off, want in [("DIR", DIR, 0x00), ("DATA", DATA, 0x00),
                                ("PIN", PIN, 0x00), ("MASK", MASK, 0xff),
                                ("PENDING", PENDING, 0x00),
                                ("IRQ_STATUS", IRQ_STATUS, 0x00)]:
            expect(f"reset:{name}", q.readl(GPIO_BASE + off), want, checks)
        expect("reset:PLIC_pending", q.readl(PLIC_PENDING), 0x0, checks)
        expect("reset:MSWI_msip intact", q.readl(MSWI_MSIP), 0x0, checks)
        n, delta = log_delta(log_path, n)
        expect_silent("reset:no extra errors", delta)

        rc = finish(proc, q, qemu, tmp)
        passed = sum(1 for c in checks if c[3])
        total_records = len(read_log_lines(log_path))
        print(f"GS011_SIDE_EFFECT_PASS checks={passed}/{len(checks)} "
              f"guest_errors={total_records} exit_code={rc}")
        if passed != len(checks) or rc != 66 or total_records != 1:
            raise TestFailure("side-effect invariant mismatch")
        print("GS011_SIDE_EFFECT_OK")
        return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--qemu", required=True, help="main-patched qemu-system-riscv64")
    ap.add_argument("--qemu-bad", help="bad-patched qemu-system-riscv64 (bad-property mode)")
    ap.add_argument("--mode", choices=["illegal", "bad-property", "side-effect", "all"],
                    default="all")
    args = ap.parse_args()
    qemu = os.path.abspath(args.qemu)
    qemu_bad = os.path.abspath(args.qemu_bad) if args.qemu_bad else None
    modes = ["illegal", "bad-property", "side-effect"] if args.mode == "all" else [args.mode]
    rc = 0
    for m in modes:
        print(f"\n$ python3 run_debug.py --qemu \"$QEMU\" "
              f"--qemu-bad \"$QEMU_BAD\" --mode {m}\n")
        if m == "illegal":
            rc |= run_illegal(qemu)
        elif m == "bad-property":
            if not qemu_bad:
                raise TestFailure("--qemu-bad is required for bad-property mode")
            rc |= run_bad_property(qemu, qemu_bad)
        else:
            rc |= run_side_effect(qemu)
        if rc:
            break
    if args.mode == "all" and rc == 0:
        print("\nGS011_ALL_OK")
    return rc


if __name__ == "__main__":
    sys.exit(main())
