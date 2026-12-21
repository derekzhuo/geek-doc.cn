#!/usr/bin/env python3
"""Check the saved xv6 GDB transcript for the observations used in the article."""
from pathlib import Path
import re
import sys


def main() -> int:
    out = Path(sys.argv[1])
    log = (out / "run1.log").read_text(encoding="utf-8", errors="replace")
    serial = (out / "serial.log").read_text(encoding="utf-8", errors="replace")
    checks = []

    def check(name: str, condition: bool) -> None:
        checks.append((name, condition))

    commit = (out / "commit.txt").read_text().strip()
    check("xv6 baseline commit", commit == "fa2ddcb7ca87a77af579380a6eafd5aff163b44f")
    for n in range(10):
        check(f"GDB checkpoint {n}", f"=== CHECK {n}:" in log)
    check("GDB exited successfully", "gdb_rc=0" in log)
    check("SYS_read is 5", "#define SYS_read   5" in (out / "environment.log").read_text())
    check(
        "syscall trapframe holds read arguments",
        re.search(
            r"READ_SYSCALL pid=2 name=sh a7=5 tf\.a0=0 tf\.a1=0x[0-9a-f]+ tf\.a2=1",
            log,
        )
        is not None,
    )
    check(
        "sys_read sees the same process and fd0",
        re.search(r"SYS_READ_ENTRY pid=2 state=4 .*fd0_type=3", log) is not None,
    )
    check(
        "argaddr and argint produced p and n",
        re.search(r"READ_ARGS_AFTER_FETCH p=0x[0-9a-f]+ n=1", log) is not None,
    )
    check(
        "current proc and init slot are readable",
        re.search(
            r"PROC_ARRAY current=0x[0-9a-f]+ base=0x[0-9a-f]+ init_pid=1 init_state=2 init_name=init slot1_state=4",
            log,
        )
        is not None,
    )
    check("single QEMU thread reported", "Thread 1" in log)
    check("shell reached its prompt", "init: starting sh" in serial and "$ " in serial)
    check("no GDB inspection error", "Cannot access memory" not in log)
    check(
        "upstream reference unchanged before and after",
        (out / "upstream-before.diff").stat().st_size == 0
        and (out / "upstream-after.diff").read_text().strip()
        == "=== upstream diff after experiment ===",
    )

    failed = [name for name, ok in checks if not ok]
    for name, ok in checks:
        print(f"{'PASS' if ok else 'FAIL'} {name}")
    print(f"ALL {len(checks)} CHECKS PASSED" if not failed else f"{len(failed)} CHECKS FAILED")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
