#!/usr/bin/env python3
"""Check the evidence produced by experiment.sh without changing it."""

from pathlib import Path
import sys


def main() -> int:
    out = Path(sys.argv[1])
    checks = []

    def check(name, text, needle):
        checks.append((name, needle in text))

    environment = (out / "environment.log").read_text(errors="replace")
    boot = (out / "opensbi-xv6-boot.log").read_text(errors="replace")
    calls = (out / "sbi-calls.log").read_text(errors="replace")
    overlap = (out / "default-bios-overlap.log").read_text(errors="replace")
    audit = (out / "source-audit.log").read_text(errors="replace")

    check("fixed xv6 commit", environment, "fa2ddcb7ca87a77af579380a6eafd5aff163b44f")
    check("QEMU 8.2.2", environment, "QEMU emulator version 8.2.2")
    check("OpenSBI v1.3 banner", boot, "OpenSBI v1.3")
    check("SBI runtime version 1.0", boot, "Runtime SBI Version       : 1.0")
    check("payload next address", boot, "Domain0 Next Address      : 0x0000000080200000")
    check("payload next mode", boot, "Domain0 Next Mode         : S-mode")
    check("BASE spec version", boot, "sbi base: spec error=0x0 value=0x1000000")
    check("BASE implementation", boot, "sbi base: impl error=0x0 value=0x1")
    check("BASE implementation version", boot, "sbi base: version error=0x0 value=0x10003")
    for name in ("TIME", "IPI", "RFENCE", "HSM", "SRST", "DBCN"):
        check(f"{name} probe supported", boot, f"sbi probe {name}: error=0x0 value=0x1")
    check("xv6 shell started", boot, "init: starting sh")
    check("ls reads README", boot, "README")
    check("boot observation ended by timeout", boot, "timeout_rc=124")
    check("nine BASE ecalls traced", calls, "SBI_BASE ecall hit=9")
    check("TIME EID traced", calls, "EID=0x54494d45 FID=0")
    check("BASE EID traced", calls, "EID=0x10 FID=3")
    check("timerinit caller", calls, "timerinit +")
    check("clockintr caller", calls, "clockintr +")
    check("unmodified ELF overlaps OpenSBI", overlap, "Some ROM regions are overlapping")
    check("pristine xv6 has no SBI source call", audit, "no SBI references in kernel/")

    failed = [name for name, ok in checks if not ok]
    for name, ok in checks:
        print(f"{'PASS' if ok else 'FAIL'}  {name}")
    print(f"\n{len(checks) - len(failed)}/{len(checks)} checks passed")
    if failed:
        print("failed: " + ", ".join(failed), file=sys.stderr)
        return 1
    print(f"ALL {len(checks)} CHECKS PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
