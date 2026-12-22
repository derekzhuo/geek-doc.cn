#!/usr/bin/env python3
"""Check the saved xv6 trap round-trip GDB transcripts used in the article."""
from pathlib import Path
import re
import sys


def main() -> int:
    out = Path(sys.argv[1])
    run1 = (out / "run1.log").read_text(encoding="utf-8", errors="replace")
    run2 = (out / "run2.log").read_text(encoding="utf-8", errors="replace")
    serial1 = (out / "serial-run1.log").read_text(encoding="utf-8", errors="replace")
    serial2 = (out / "serial-run2.log").read_text(encoding="utf-8", errors="replace")
    env = (out / "environment.log").read_text(encoding="utf-8", errors="replace")
    checks = []

    def check(name: str, condition: bool) -> None:
        checks.append((name, condition))

    commit = (out / "commit.txt").read_text().strip()
    check("xv6 baseline commit", commit == "fa2ddcb7ca87a77af579380a6eafd5aff163b44f")
    check("QEMU 8.2.2 recorded", "QEMU emulator version 8.2.2" in env)
    check("gdb-multiarch 15.1 recorded", "GNU gdb (Ubuntu 15.1" in env)
    for n in range(25):
        check(f"run1 checkpoint {n}", f"=== CHECK {n}:" in run1)
    for n in range(9):
        check(f"run2 checkpoint {n}", f"=== CHECK {n}:" in run2)
    check("run1 GDB session rc 0", "gdb_rc=0" in run1)
    check("run2 GDB session rc 0", "gdb_rc=0" in run2)

    # run1: read syscall round trip
    check(
        "run1 uservec entry: stvec and pc at TRAMPOLINE",
        re.search(r"=== CHECK 1:.*?pc\s+0x3ffffff000\b.*?stvec\s+0x3ffffff000\b", run1, re.S) is not None,
    )
    check(
        "run1 uservec entry: sepc/scause/stval/satp",
        re.search(
            r"=== CHECK 1:.*?satp\s+0x8000000000087f41\b.*?sepc\s+0xc48\b.*?scause\s+0x8\b.*?stval\s+0x0\b",
            run1,
            re.S,
        ) is not None,
    )
    check(
        "run1 trapframe before save carries kernel_satp/kernel_sp/kernel_trap/epc",
        re.search(
            r"0x3fffffe000:.*0x8000000000087fff.*0x0000003fffffc000.*\n"
            r"0x3fffffe010:.*0x000000008000259a.*0x0000000000000c4c",
            run1,
        ) is not None,
    )
    check(
        "run1 after ld sp: sp switched to kernel stack top",
        re.search(r"=== CHECK 4:.*?sp\s+0x3fffffc000\b", run1, re.S) is not None,
    )
    check(
        "run1 after ld tp: tp becomes kernel_hartid 0",
        re.search(r"=== CHECK 5:.*?tp\s+0x0\b", run1, re.S) is not None,
    )
    check(
        "run1 t0 loads usertrap address",
        re.search(r"=== CHECK 6:.*?t0\s+0x8000259a\b", run1, re.S) is not None,
    )
    check(
        "run1 t1 loads kernel satp",
        re.search(r"=== CHECK 7:.*?t1\s+0x8000000000087fff\b", run1, re.S) is not None,
    )
    check(
        "run1 satp switches user -> kernel after csrw satp,t1",
        re.search(r"=== CHECK 8:.*?satp\s+0x8000000000087f41\b", run1, re.S) is not None
        and re.search(r"=== CHECK 9:.*?satp\s+0x8000000000087fff\b", run1, re.S) is not None,
    )
    check(
        "run1 jalr t0 reaches usertrap with kernel stack and a0=TRAPFRAME",
        re.search(
            r"=== CHECK 11:.*?pc\s+0x8000259a\b.*?sp\s+0x3fffffc000\b.*?a0\s+0x3fffffe000\b",
            run1,
            re.S,
        ) is not None,
    )
    check(
        "run1 usertrap entry reads current proc sh and its trapframe/kstack/pagetable",
        re.search(
            r"pid=2 name=sh\s+\$1 = 0x87f55000\s+\$2 = 0x3fffffb000\s+\$3 = 0x87f41000",
            run1,
        ) is not None,
    )
    check(
        "run1 prepare_return entry: trapframe epc already 0xc4c after +4",
        re.search(r"=== CHECK 12:.*?\$9 = 0xc4c\s+\$10 = 0x5\s+\$11 = 0x1", run1, re.S) is not None,
    )
    check(
        "run1 prepare_return rewrites stvec to TRAMPOLINE",
        re.search(r"=== CHECK 13:.*?stvec\s+0x80005570\b", run1, re.S) is not None
        and re.search(r"=== CHECK 14:.*?stvec\s+0x3ffffff000\b", run1, re.S) is not None,
    )
    check(
        "run1 prepare_return loads sepc from trapframe->epc (0xc4c), not the live sepc",
        re.search(r"=== CHECK 15:.*?sepc\s+(?!0xc4c\b)0x[0-9a-f]+", run1, re.S) is not None
        and re.search(r"=== CHECK 16:.*?sepc\s+0xc4c\b", run1, re.S) is not None,
    )
    check(
        "run1 userret entry receives user satp in a0 while kernel satp active",
        re.search(
            r"=== CHECK 17:.*?a0\s+0x8000000000087f41\b.*?satp\s+0x8000000000087fff\b",
            run1,
            re.S,
        ) is not None,
    )
    check(
        "run1 userret switches satp back to user page table",
        re.search(r"=== CHECK 20:.*?satp\s+0x8000000000087f41\b", run1, re.S) is not None,
    )
    check(
        "run1 trapframe a0 holds read return value 1 before restore",
        re.search(r"0x3fffffe070:\s+0x0000000000000001\s+0x0000000000004f1f", run1) is not None,
    )
    check(
        "run1 sret: restored a0=1, sepc=0xc4c, user satp",
        re.search(
            r"=== CHECK 23:.*?a0\s+0x1\s+1\b.*?sepc\s+0xc4c\b.*?satp\s+0x8000000000087f41\b",
            run1,
            re.S,
        ) is not None,
    )
    check(
        "run1 after sret lands at user pc 0xc4c with SIE set",
        re.search(
            r"=== CHECK 24:.*?pc\s+0xc4c\b.*?sstatus\s+0x200000022\b",
            run1,
            re.S,
        ) is not None,
    )

    # run2: exec syscall round trip
    check(
        "run2 uservec entry: a7=7 SYS_exec, a0=0x2020 path pointer, sepc=0xc68",
        re.search(
            r"=== CHECK 1:.*?a0\s+0x2020\b.*?a7\s+0x7\b.*?sepc\s+0xc68\b.*?scause\s+0x8\b",
            run2,
            re.S,
        ) is not None,
    )
    check(
        "run2 sscratch holds stale 0x10000 before csrw",
        re.search(r"=== CHECK 1:.*?sscratch\s+0x10000\b", run2, re.S) is not None,
    )
    check(
        "run2 csrw sscratch,a0 rescues user a0=0x2020",
        re.search(r"=== CHECK 2:.*?a0\s+0x2020\b.*?sscratch\s+0x2020\b", run2, re.S) is not None,
    )
    check(
        "run2 trapframe a0/a1/a7 saved from user registers",
        re.search(
            r"=== CHECK 3:.*?0x3fffffe070:\s+0x0000000000002020\s+0x0000000000014f58"
            r".*?0x3fffffe0a0:.*0x0000000000000007",
            run2,
            re.S,
        )
        is not None,
    )
    check(
        "run2 exec changes process name to ls and sets epc to 0x26c",
        re.search(
            r"=== CHECK 5:.*?pid=3 name=ls.*?\$8 = 0x26c.*?\$9 = 0x7\s+\$10 = 0x1\s+\$11 = 0x3fe0",
            run2,
            re.S,
        ) is not None,
    )
    check(
        "run2 kernel trap during exec overwrote sepc/scause but trapframe epc survives",
        re.search(
            r"=== CHECK 5:.*?sepc\s+0x80001df0\b.*?scause\s+0x8000000000000009\b",
            run2,
            re.S,
        ) is not None,
    )
    check(
        "run2 userret gets new post-exec page table satp 0x8000000000087f25",
        re.search(r"=== CHECK 6:.*?a0\s+0x8000000000087f25\b", run2, re.S) is not None,
    )
    check(
        "run2 sret uses sepc 0x26c and lands at user pc 0x26c",
        re.search(r"=== CHECK 7:.*?sepc\s+0x26c\b", run2, re.S) is not None
        and re.search(r"=== CHECK 8:.*?pc\s+0x26c\b", run2, re.S) is not None,
    )

    check("run1 serial shows shell prompt and ls output", "init: starting sh" in serial1 and "$ ls" in serial1 and "console" in serial1)
    check("run2 serial shows shell prompt and ls output", "init: starting sh" in serial2 and "$ ls" in serial2 and "console" in serial2)
    check("no GDB inspection error in run1", "Cannot access memory" not in run1 and "No symbol" not in run1)
    check("no GDB inspection error in run2", "Cannot access memory" not in run2 and "No symbol" not in run2)
    check(
        "upstream xv6 source unchanged before and after",
        (out / "upstream-before.diff").stat().st_size == 0
        and (out / "upstream-after.diff").stat().st_size == 0,
    )

    failed = [name for name, ok in checks if not ok]
    for name, ok in checks:
        print(f"{'PASS' if ok else 'FAIL'} {name}")
    print(f"ALL {len(checks)} CHECKS PASSED" if not failed else f"{len(failed)} CHECKS FAILED")
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
