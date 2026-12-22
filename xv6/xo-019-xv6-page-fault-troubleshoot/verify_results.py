#!/usr/bin/env python3
"""Recompute expected page-fault outcomes from kernel/trap.c, kernel/vm.c, copyin/copyout."""

import argparse
import json
import re
import sys
from pathlib import Path

PGSIZE = 4096
TRAPFRAME = 0x3FFFFFE000
MAXVA = 1 << 38
FILEDATA = 0x6120736920367678  # first 8 bytes of README: "xv6 is a"

# Expected outcomes derived from the stock xv6 branch logic:
#   usertrap(): scause 13 -> vmfault(psz=r_stval(), read=1), scause 15 -> read=0
#   copyin/copyout(): walkaddr()==0 -> vmfault(psz=p->sz, read=1/0)
#   vmfault(): if va >= psz return 0; if ismapped(PGROUNDDOWN(va)) return 0;
#              else kalloc + memset + mappages(R|W|U) and return pa != 0
#   usertrap() kills only when vmfault() returns 0 on scause 13/15.
EXPECTED = [
    {
        "name": "high-trapframe-load",
        "family": "A-high-address",
        "origin": "usertrap",
        "scause": 0xD,
        "stval": TRAPFRAME,
        "read": 1,
        "va_ge_psz": True,
        "ismapped": 1,
        "vmfault_ok": False,
        "parent_status": -1,
        "reason": "TRAPFRAME has PTE_V=1 but PTE_U=0; load gives scause 0xd; "
                  "va >= psz makes vmfault return 0 before ismapped matters",
    },
    {
        "name": "high-trapframe-store",
        "family": "A-high-address",
        "origin": "usertrap",
        "scause": 0xF,
        "stval": TRAPFRAME,
        "read": 0,
        "va_ge_psz": True,
        "ismapped": 1,
        "vmfault_ok": False,
        "parent_status": -1,
        "reason": "store to TRAPFRAME gives scause 0xf; va >= psz -> vmfault returns 0 -> kill",
    },
    {
        "name": "lazy-heap-load",
        "family": "A-high-address",
        "origin": "usertrap",
        "scause": 0xD,
        "stval": "BASE",
        "read": 1,
        "va_ge_psz": False,
        "ismapped": 0,
        "vmfault_ok": True,
        "after": 0,
        "parent_status": 0,
        "reason": "sbrklazy page has va < psz and no leaf PTE; vmfault installs zero page",
    },
    {
        "name": "above-sz-load",
        "family": "A-high-address",
        "origin": "usertrap",
        "scause": 0xD,
        "stval": "BASE",
        "read": 1,
        "va_ge_psz": True,
        "ismapped": 0,
        "vmfault_ok": False,
        "parent_status": -1,
        "reason": "first page above sz is unmapped and va >= psz; vmfault rejects -> kill",
    },
    {
        "name": "stack-guard-overflow",
        "family": "B-stack-guard",
        "origin": "usertrap",
        "scause": "LOAD_OR_STORE",
        "stval": "GUARD_RANGE",
        "read": "FROM_SCAUSE",
        "va_ge_psz": False,
        "ismapped": 1,
        "vmfault_ok": False,
        "parent_status": -1,
        "reason": "exec() maps the guard page with PTE_V=1 and clears PTE_U; "
                  "va < psz but ismapped()==1 -> vmfault returns 0 -> kill",
    },
    {
        "name": "syscall-write-lazy",
        "family": "C-syscall-pointer",
        "origin": "copyin",
        "scause": None,
        "read": 1,
        "va_ge_psz": False,
        "ismapped": 0,
        "vmfault_ok": True,
        "rc": 8,
        "after": 0,
        "parent_status": 0,
        "reason": "copyin walkaddr fails on PTE_V=0; vmfault(psz=p->sz, read=1) "
                  "fills lazy page; write returns 8 and the page reads back as zero",
    },
    {
        "name": "syscall-write-trapframe",
        "family": "C-syscall-pointer",
        "origin": "copyin",
        "scause": None,
        "read": 1,
        "va_ge_psz": True,
        "ismapped": 1,
        "vmfault_ok": False,
        "rc": -1,
        "parent_status": 0,
        "reason": "copyin walkaddr fails on PTE_U=0; vmfault(psz=p->sz, read=1) "
                  "rejects va >= psz; write returns -1 without a usertrap",
    },
    {
        "name": "syscall-read-trapframe",
        "family": "C-syscall-pointer",
        "origin": "copyout",
        "scause": None,
        "read": 0,
        "va_ge_psz": True,
        "ismapped": 1,
        "vmfault_ok": False,
        "rc": -1,
        "parent_status": 0,
        "reason": "copyout walkaddr fails on PTE_U=0; vmfault rejects va >= psz; "
                  "read returns -1 without a usertrap",
    },
    {
        "name": "syscall-read-lazy",
        "family": "C-syscall-pointer",
        "origin": "copyout",
        "scause": None,
        "read": 0,
        "va_ge_psz": False,
        "ismapped": 0,
        "vmfault_ok": True,
        "rc": 8,
        "after": FILEDATA,
        "parent_status": 0,
        "reason": "copyout walkaddr fails on PTE_V=0; vmfault fills zero page; "
                  "read copies README's first 8 bytes into it",
    },
]

BEGIN = re.compile(r"^XO019 BEGIN name=(\S+)$")
PARENT = re.compile(r"^XO019 PARENT name=(\S+) child=(\d+) status=(-?\d+)$")
TARGET = re.compile(r"^XO019 SCENARIO=(\S+) STEP=target va=0x([0-9a-fA-F]+)$")
BASE = re.compile(r"^XO019 SCENARIO=(\S+) STEP=base va=0x([0-9a-fA-F]+)(?: fd=(-?\d+))?$")
GUARD = re.compile(
    r"^XO019 SCENARIO=(\S+) STEP=guard va=0x([0-9a-fA-F]+) sp=0x([0-9a-fA-F]+)$"
)
ACCESS = re.compile(r"^XO019 SCENARIO=(\S+) STEP=access(.*)$")
UPTRAP = re.compile(
    r"^usertrap\(\): unexpected scause 0x([0-9a-fA-F]+) pid=(\d+)$",
    re.MULTILINE,
)
SEPC_STVAL = re.compile(r"^\s*sepc=0x([0-9a-fA-F]+) stval=0x([0-9a-fA-F]+)$")
VMFAULT = re.compile(
    r"^XO019_VMFAULT va=0x([0-9a-fA-F]+) psz=0x([0-9a-fA-F]+) "
    r"read=(\d+) ismapped=(-?\d+)$",
    re.MULTILINE,
)
VMFAULT_RESULT = re.compile(
    r"^XO019_VMFAULT_RESULT ret=0x([0-9a-fA-F]+)$", re.MULTILINE
)


def parse_segments(lines):
    segments = []
    current = None
    for idx, line in enumerate(lines):
        m = BEGIN.match(line)
        if m:
            current = {"name": m.group(1), "begin_line": idx + 1, "lines": []}
            segments.append(current)
            continue
        if current is None:
            continue
        current["lines"].append((idx + 1, line))
        m = PARENT.match(line)
        if m:
            current["parent_line"] = idx + 1
            current = None
    return segments


def verify(text):
    errors = []
    lines = text.split("\n")
    segments = parse_segments(lines)
    parsed = []

    if len(segments) != len(EXPECTED):
        errors.append(f"scenario count {len(segments)} != expected {len(EXPECTED)}")

    for i, seg in enumerate(segments):
        spec = EXPECTED[i] if i < len(EXPECTED) else None
        entry = {
            "name": seg["name"],
            "begin_line": seg["begin_line"],
            "parent_line": seg.get("parent_line"),
        }
        if spec is None:
            errors.append(f"segment {i}: unexpected scenario {seg['name']}")
            parsed.append(entry)
            continue
        if seg["name"] != spec["name"]:
            errors.append(f"segment {i}: order mismatch {seg['name']} != {spec['name']}")
        if "parent_line" not in seg:
            errors.append(f"{spec['name']}: missing PARENT line")
            parsed.append(entry)
            continue

        target_m = base_m = guard_m = access_m = parent_m = None
        traps = []
        vmfaults = []
        results = []
        for lineno, line in seg["lines"]:
            if (m := TARGET.match(line)):
                target_m = (lineno, m)
                continue
            if (m := BASE.match(line)):
                base_m = (lineno, m)
                continue
            if (m := GUARD.match(line)):
                guard_m = (lineno, m)
                continue
            if (m := ACCESS.match(line)):
                access_m = (lineno, m)
                continue
            if (m := PARENT.match(line)):
                parent_m = (lineno, m)
                continue
            if (m := VMFAULT.match(line)):
                vmfaults.append((lineno, m))
                continue
            if (m := VMFAULT_RESULT.match(line)):
                results.append((lineno, m))
                continue
            if (m := UPTRAP.match(line)):
                scause = int(m.group(1), 16)
                pid = int(m.group(2))
                stval = None
                sepc = None
                for next_lineno, next_line in seg["lines"]:
                    if next_lineno == lineno + 1:
                        sm = SEPC_STVAL.match(next_line)
                        if sm:
                            sepc = int(sm.group(1), 16)
                            stval = int(sm.group(2), 16)
                        break
                traps.append({"line": lineno, "scause": scause, "pid": pid,
                              "sepc": sepc, "stval": stval})

        _, pm = parent_m
        child_pid = int(pm.group(2))
        status = int(pm.group(3))
        entry["child_pid"] = child_pid
        entry["parent_status"] = status
        if pm.group(1) != spec["name"]:
            errors.append(f"{spec['name']}: PARENT name mismatch")
        if status != spec["parent_status"]:
            errors.append(
                f"{spec['name']}: wait status {status} != expected {spec['parent_status']}"
            )

        # Determine the target virtual address from the scenario's own STEP line.
        va = None
        psz_expected = None
        if target_m is not None:
            _, tm = target_m
            if tm.group(1) != spec["name"]:
                errors.append(f"{spec['name']}: STEP=target name mismatch")
            va = int(tm.group(2), 16)
        elif base_m is not None:
            _, bm = base_m
            if bm.group(1) != spec["name"]:
                errors.append(f"{spec['name']}: STEP=base name mismatch")
            va = int(bm.group(2), 16)
            if spec["name"] in ("lazy-heap-load", "syscall-write-lazy",
                                "syscall-read-lazy"):
                psz_expected = va + PGSIZE
            if bm.group(3) is not None:
                entry["fd"] = int(bm.group(3))
        elif guard_m is not None:
            _, gm = guard_m
            if gm.group(1) != spec["name"]:
                errors.append(f"{spec['name']}: STEP=guard name mismatch")
            guard = int(gm.group(2), 16)
            sp = int(gm.group(3), 16)
            entry["guard"] = f"0x{guard:x}"
            entry["sp"] = f"0x{sp:x}"
            if guard % PGSIZE != 0 or not (guard <= (sp & ~(PGSIZE - 1))):
                errors.append(f"{spec['name']}: guard/sp relation invalid")
            if guard >= MAXVA:
                errors.append(f"{spec['name']}: guard above MAXVA")
        else:
            errors.append(f"{spec['name']}: missing STEP=target/base/guard line")

        if va is not None:
            entry["va"] = f"0x{va:x}"
            if va == 0 or va >= MAXVA or va % PGSIZE != 0:
                errors.append(f"{spec['name']}: invalid page-aligned VA 0x{va:x}")

        # Check the single vmfault invocation and its branch decision.
        if len(vmfaults) != 1:
            errors.append(f"{spec['name']}: expected 1 XO019_VMFAULT, got {len(vmfaults)}")
        if len(results) != 1:
            errors.append(f"{spec['name']}: expected 1 XO019_VMFAULT_RESULT, got {len(results)}")
        if vmfaults and results:
            vlineno, vm = vmfaults[0]
            rlineno, rm = results[0]
            f_va = int(vm.group(1), 16)
            psz = int(vm.group(2), 16)
            read = int(vm.group(3))
            ismapped = int(vm.group(4))
            ret = int(rm.group(1), 16)
            entry["vmfault"] = {
                "va": f"0x{f_va:x}",
                "psz": f"0x{psz:x}",
                "read": read,
                "ismapped": ismapped,
                "ret": f"0x{ret:x}",
            }
            # usertrap passes raw stval, copyin/copyout pass PGROUNDDOWN(va)
            if spec["origin"] == "usertrap":
                if f_va % PGSIZE != 0:
                    pass  # unaligned stval is legitimate from a user load/store
            elif f_va % PGSIZE != 0:
                errors.append(f"{spec['name']}: copy path must pass page-aligned va")
            if psz_expected is not None and psz != psz_expected:
                errors.append(
                    f"{spec['name']}: psz 0x{psz:x} != expected 0x{psz_expected:x}"
                )
            if not (PGSIZE < psz < TRAPFRAME):
                errors.append(f"{spec['name']}: psz 0x{psz:x} out of plausible user range")
            if rlineno != vlineno + 1:
                errors.append(f"{spec['name']}: VMFAULT_RESULT not adjacent to VMFAULT")
            if va is not None and (f_va != va or (f_va & ~(PGSIZE - 1)) != va):
                errors.append(f"{spec['name']}: vmfault va 0x{f_va:x} != target 0x{va:x}")
            if read != spec["read"] and spec["read"] != "FROM_SCAUSE":
                errors.append(f"{spec['name']}: vmfault read={read} != expected {spec['read']}")
            if ismapped != spec["ismapped"]:
                errors.append(
                    f"{spec['name']}: vmfault ismapped={ismapped} != {spec['ismapped']}"
                )
            va_ge_psz = f_va >= psz
            if va_ge_psz != spec["va_ge_psz"]:
                errors.append(
                    f"{spec['name']}: va>=psz {va_ge_psz} != expected {spec['va_ge_psz']}"
                )
            vmfault_ok = ret != 0
            if vmfault_ok != spec["vmfault_ok"]:
                errors.append(
                    f"{spec['name']}: vmfault_ok {vmfault_ok} != {spec['vmfault_ok']}"
                )
            if vmfault_ok:
                if ret % PGSIZE != 0 or not (0x80000000 <= ret < 0x88000000):
                    errors.append(f"{spec['name']}: returned pa 0x{ret:x} not in RAM")
            if spec["origin"] == "usertrap" and spec["scause"] != "LOAD_OR_STORE":
                want_read = 1 if spec["scause"] == 0xD else 0
                if read != want_read:
                    errors.append(f"{spec['name']}: read={read} != scause-derived {want_read}")

        # Check usertrap traps and access line.
        entry["traps"] = traps
        expect_kill = spec["parent_status"] == -1
        if expect_kill:
            if access_m is not None and "RESULT=NOT_HIT" not in access_m.group(2):
                errors.append(f"{spec['name']}: STEP=access should not appear on killed child")
            if len(traps) != 1:
                errors.append(f"{spec['name']}: expected 1 unexpected scause, got {len(traps)}")
            else:
                t = traps[0]
                if spec["scause"] == "LOAD_OR_STORE":
                    if t["scause"] not in (0xD, 0xF):
                        errors.append(
                            f"{spec['name']}: scause 0x{t['scause']:x} not in {{0xd,0xf}}"
                        )
                elif t["scause"] != spec["scause"]:
                    errors.append(
                        f"{spec['name']}: scause 0x{t['scause']:x} != 0x{spec['scause']:x}"
                    )
                if t["pid"] != child_pid:
                    errors.append(f"{spec['name']}: trap pid != child {child_pid}")
                stval = t["stval"]
                entry["scause"] = f"0x{t['scause']:x}"
                entry["sepc"] = None if t["sepc"] is None else f"0x{t['sepc']:x}"
                entry["stval"] = None if stval is None else f"0x{stval:x}"
                if stval is None:
                    errors.append(f"{spec['name']}: missing sepc/stval line")
                elif spec["stval"] == "GUARD_RANGE":
                    guard = int(entry["guard"], 16)
                    if not (guard <= stval < guard + PGSIZE):
                        errors.append(
                            f"{spec['name']}: stval 0x{stval:x} outside guard "
                            f"[0x{guard:x},0x{guard + PGSIZE:x})"
                        )
                    want_read = 1 if t["scause"] == 0xD else 0
                    if vmfaults and int(vmfaults[0][1].group(3)) != want_read:
                        errors.append(f"{spec['name']}: vmfault read mismatch with scause")
                elif spec["stval"] == "BASE":
                    if stval != va:
                        errors.append(f"{spec['name']}: stval 0x{stval:x} != va 0x{va:x}")
                elif stval != spec["stval"]:
                    errors.append(
                        f"{spec['name']}: stval 0x{stval:x} != 0x{spec['stval']:x}"
                    )
        else:
            if traps:
                errors.append(f"{spec['name']}: unexpected scause on surviving child: {traps}")
            if access_m is None:
                errors.append(f"{spec['name']}: missing STEP=access line")
            else:
                rest = access_m[1].group(2)
                entry["access"] = rest.strip()
                if "rc=" in rest:
                    rc = int(re.search(r"rc=(-?\d+)", rest).group(1))
                    entry["rc"] = rc
                    if rc != spec["rc"]:
                        errors.append(f"{spec['name']}: rc {rc} != expected {spec['rc']}")
                if "after=" in rest:
                    after = int(re.search(r"after=0x([0-9a-fA-F]+)", rest).group(1), 16)
                    entry["after"] = f"0x{after:x}"
                    if after != spec["after"]:
                        errors.append(
                            f"{spec['name']}: after 0x{after:x} != expected 0x{spec['after']:x}"
                        )
                if spec.get("rc") is not None and "rc=" not in rest:
                    errors.append(f"{spec['name']}: missing rc in STEP=access")

        parsed.append(entry)

    if "xv6 kernel panic" in text:
        errors.append("kernel panic observed in transcript")
    if "XO019 ALL_SCENARIOS_DONE" not in text:
        errors.append("missing XO019 ALL_SCENARIOS_DONE")

    all_traps = UPTRAP.findall(text)
    expected_kills = sum(1 for s in EXPECTED if s["parent_status"] == -1)
    if len(all_traps) != expected_kills:
        errors.append(f"total unexpected scause lines {len(all_traps)} != {expected_kills}")
    if len(VMFAULT.findall(text)) != len(EXPECTED):
        errors.append("total XO019_VMFAULT lines != scenario count")
    if len(VMFAULT_RESULT.findall(text)) != len(EXPECTED):
        errors.append("total XO019_VMFAULT_RESULT lines != scenario count")
    tailless = "".join(hex(s["scause"]) for s in EXPECTED
                       if isinstance(s["scause"], int) and s["parent_status"] == -1)
    if tailless != "0xd0xf0xd":
        errors.append("unexpected derived scause set for deterministic A cases")

    return parsed, errors


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--results", default="results/local-1")
    args = ap.parse_args()
    results = Path(args.results)
    log_path = results / "run1.log"
    if not log_path.is_file():
        print(f"missing {log_path}", file=sys.stderr)
        return 2

    text = log_path.read_text(encoding="utf-8")
    parsed, errors = verify(text)
    (results / "parsed-results.json").write_text(
        json.dumps({"log": "run1.log", "scenarios": parsed}, ensure_ascii=False, indent=2)
        + "\n",
        encoding="utf-8",
    )
    summary = {
        "log": log_path.name,
        "log_lines": len(text.splitlines()),
        "scenarios_checked": len(parsed),
        "unexpected_scause_count": len(UPTRAP.findall(text)),
        "vmfault_count": len(VMFAULT.findall(text)),
        "errors": errors,
        "result": "PASS" if not errors else "FAIL",
    }
    (results / "verified-summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    for e in errors:
        print("FAIL:", e)
    print(
        f"[xo019] verify {summary['result']} scenarios={summary['scenarios_checked']} "
        f"unexpected_scause={summary['unexpected_scause_count']} "
        f"vmfault={summary['vmfault_count']} errors={len(errors)}"
    )
    return 0 if not errors else 1


if __name__ == "__main__":
    raise SystemExit(main())
