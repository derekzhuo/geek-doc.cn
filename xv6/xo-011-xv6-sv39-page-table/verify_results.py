#!/usr/bin/env python3
"""Independent verification of the XO-011 Sv39 page-table walk evidence.

Recomputes every Sv39 step from raw PTE words in the gdb transcript and
checks that the hand-arithmetic chain and the gdb chain agree.
Uses only the Python standard library.
"""

import argparse
import json
import re
import sys
from pathlib import Path

COMMIT = "fa2ddcb7ca87a77af579380a6eafd5aff163b44f"
IMAGE_ID = "sha256:2dd97e02e93d44e8f4e877671b38523c827bc2544dade2564ddb40561ece521c"
MASK44 = (1 << 44) - 1

EXPECTED = {
    "sh_stack": {"va": 0x4000, "flags": 0xD7, "u": 1, "r": 1, "w": 1, "x": 0, "a": 1, "d": 1},
    "trapframe": {"va": 0x3FFFFFE000, "flags": 0xC7, "u": 0, "r": 1, "w": 1, "x": 0, "a": 1, "d": 1},
    "sh_text0": {"va": 0x0, "flags": 0x5B, "u": 1, "r": 1, "w": 0, "x": 1, "a": 1, "d": 0},
}


class Checks:
    def __init__(self):
        self.passed = 0
        self.failed = []

    def check(self, name, cond, detail=""):
        if cond:
            self.passed += 1
            print("PASS  %-42s %s" % (name, detail))
        else:
            self.failed.append({"check": name, "detail": detail})
            print("FAIL  %-42s %s" % (name, detail))


def decode(pte):
    return {
        "flags": pte & 0x3FF,
        "V": (pte >> 0) & 1,
        "R": (pte >> 1) & 1,
        "W": (pte >> 2) & 1,
        "X": (pte >> 3) & 1,
        "U": (pte >> 4) & 1,
        "G": (pte >> 5) & 1,
        "A": (pte >> 6) & 1,
        "D": (pte >> 7) & 1,
        "ppn": (pte >> 10) & MASK44,
        "reserved": pte >> 54,
    }


def parse_hex(s):
    return int(s, 16)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--results", default="results/local-1")
    args = ap.parse_args()
    rd = Path(args.results)
    c = Checks()

    required = [
        "environment.log", "source-commit.txt", "source-before.sha256",
        "source-after.sha256", "build.log", "build-hashes.txt",
        "qemu-cmd.txt", "run1.log", "run1.raw.log", "console.log",
        "gdbwalk-observations.json", "handwalk.log", "handwalk.json", "session.json",
    ]
    missing = [f for f in required if not (rd / f).is_file() or (rd / f).stat().st_size == 0]
    c.check("files_present", not missing, "missing=%s" % missing)
    if missing:
        print("\nFAILED: missing required files")
        return 1

    run_text = (rd / "run1.log").read_text(encoding="utf-8")
    console = (rd / "console.log").read_text(encoding="utf-8")
    envlog = (rd / "environment.log").read_text(encoding="utf-8")
    buildlog = (rd / "build.log").read_text(encoding="utf-8")
    obs = json.loads((rd / "gdbwalk-observations.json").read_text(encoding="utf-8"))
    hand = json.loads((rd / "handwalk.json").read_text(encoding="utf-8"))
    handlog = (rd / "handwalk.log").read_text(encoding="utf-8")

    # --- source / image / build ---
    commit = (rd / "source-commit.txt").read_text(encoding="utf-8").strip()
    c.check("source_commit", commit == COMMIT, commit)
    c.check("environment_image_id", IMAGE_ID in envlog, "image ID recorded")
    c.check("environment_commit", ("source_commit_expected=%s" % COMMIT) in envlog)
    c.check("environment_platform", "platform=linux/amd64" in envlog)
    c.check("build_ok_marker", "XO011_BUILD_OK" in buildlog)
    same_hash = ((rd / "source-before.sha256").read_text(encoding="utf-8") ==
                 (rd / "source-after.sha256").read_text(encoding="utf-8"))
    c.check("source_hashes_unchanged", same_hash, "read-only session left tree unchanged")

    # --- transcript shape ---
    lines = run_text.splitlines()
    c.check("run1_first_line_command", lines[0].startswith("$ gdb-multiarch -q -nx kernel/kernel"), lines[0][:64])
    c.check("run1_last_line_exit", lines[-1] == "[gdb exit=0]", lines[-1])
    c.check("run1_line_count", len(lines) >= 100, "%d lines" % len(lines))
    for bad in ["Cannot access memory", "Wrong number", "No symbol", "gdb prompt timeout"]:
        c.check("run1_no_" + bad.replace(" ", "_"), bad not in run_text)

    tokens = (rd / "qemu-cmd.txt").read_text(encoding="utf-8").split()
    for tok in ["-machine", "virt", "-bios", "none", "-m", "128M", "-smp", "1", "-nographic", "-s"]:
        c.check("qemu_token_" + tok, tok in tokens)
    c.check("qemu_no_startup_halt", "-S" not in tokens)

    # --- attach / kernel satp ---
    m = re.search(r"GDBMARK attach kernel_satp=(0x[0-9a-f]+) kernel_pagetable=(0x[0-9a-f]+)", run_text)
    c.check("marker_attach", bool(m))
    if not m:
        return report(c, rd)
    ksatp = parse_hex(m.group(1))
    kp = parse_hex(m.group(2))
    c.check("kernel_satp_formula", ksatp == ((8 << 60) | (kp >> 12)),
            "satp=0x%016x pagetable=0x%x" % (ksatp, kp))

    # --- usertrap: sh pagetable and expected satp ---
    pat = (r"GDBMARK usertrap pid=(\d+) name=(\S+) pagetable=(0x[0-9a-f]+) sz=(0x[0-9a-f]+) "
           r"trapframe=(0x[0-9a-f]+) kernel_satp=(0x[0-9a-f]+) user_satp_expected=(0x[0-9a-f]+)")
    m = re.search(pat, run_text)
    c.check("marker_usertrap", bool(m))
    if not m:
        return report(c, rd)
    pid = int(m.group(1))
    pname = m.group(2)
    pt_pa = parse_hex(m.group(3))
    psz = parse_hex(m.group(4))
    trapframe_pa = parse_hex(m.group(5))
    ksatp_at_trap = parse_hex(m.group(6))
    usatp = parse_hex(m.group(7))
    c.check("usertrap_process_sh", pid == 2 and pname == "sh", "pid=%d name=%s" % (pid, pname))
    c.check("proc_pagetable_aligned", (pt_pa & 0xFFF) == 0, "0x%x" % pt_pa)
    c.check("proc_sz_value", psz == 0x5000, "0x%x" % psz)
    c.check("usertrap_satp_is_kernel", ksatp_at_trap == ksatp, "0x%016x" % ksatp_at_trap)
    c.check("user_satp_formula", usatp == ((8 << 60) | (pt_pa >> 12)), "0x%016x" % usatp)
    c.check("user_satp_differs_from_kernel", usatp != ksatp)
    c.check("user_satp_mode_sv39", (usatp >> 60) == 8)
    c.check("user_satp_asid_zero", ((usatp >> 44) & 0xFFFF) == 0)
    c.check("user_satp_ppn_matches_root", ((usatp & MASK44) << 12) == pt_pa)

    # --- usertrap return path: userret before/after satp switch ---
    m = re.search(r"GDBMARK userret_before pc=(0x[0-9a-f]+) satp=(0x[0-9a-f]+) a0=(0x[0-9a-f]+)", run_text)
    c.check("marker_userret_before", bool(m))
    if m:
        c.check("userret_entry_pc", parse_hex(m.group(1)) == 0x3FFFFFF09C, m.group(1))
        c.check("userret_entry_satp_kernel", parse_hex(m.group(2)) == ksatp, m.group(2))
        c.check("userret_entry_a0_user_satp", parse_hex(m.group(3)) == usatp, m.group(3))

    m = re.search(r"GDBMARK userret_after pc=(0x[0-9a-f]+) satp=(0x[0-9a-f]+) a0=(0x[0-9a-f]+) equal_expected=(\d)", run_text)
    c.check("marker_userret_after", bool(m))
    if m:
        c.check("userret_after_pc", parse_hex(m.group(1)) == 0x3FFFFFF0AC, m.group(1))
        c.check("userret_after_satp_is_user", parse_hex(m.group(2)) == usatp, m.group(2))
        c.check("userret_after_a0_is_user", parse_hex(m.group(3)) == usatp, m.group(3))
        c.check("userret_after_equal_flag", m.group(4) == "1")

    # actual CSR read printed by gdb
    c.check("gdb_info_registers_has_user_satp", ("satp           0x%016x" % usatp) in run_text,
            "info registers satp shows 0x%016x" % usatp)
    c.check("gdb_disassembly_csrw_satp", "csrw\tsatp,a0" in run_text)

    m = re.search(r"GDBMARK kernel_again satp=(0x[0-9a-f]+) pid=(\d+) kernel_satp_match=(\d)", run_text)
    c.check("marker_kernel_again", bool(m))
    if m:
        c.check("kernel_again_satp", parse_hex(m.group(1)) == ksatp, m.group(1))
        c.check("kernel_again_pid", m.group(2) == "2")
        c.check("kernel_again_match_flag", m.group(3) == "1")

    m = re.search(r"GDBMARK root root_pa=(0x[0-9a-f]+) proc_pagetable=(0x[0-9a-f]+) equal=(\d)", run_text)
    c.check("marker_root", bool(m))
    if not m:
        return report(c, rd)
    root_pa = parse_hex(m.group(1))
    c.check("root_pa_is_proc_pagetable", root_pa == pt_pa == parse_hex(m.group(2)) and m.group(3) == "1",
            "0x%x" % root_pa)
    c.check("root_pa_from_satp_ppn", root_pa == ((usatp & MASK44) << 12))

    # --- parse GDBWALK lines ---
    re1 = re.compile(r"GDBWALK\[(\w+)\] va=(0x[0-9a-f]+) vpn2=(\d+) vpn1=(\d+) vpn0=(\d+) off=(0x[0-9a-f]+)")
    re2 = re.compile(r"GDBWALK\[(\w+)\] a2=(0x[0-9a-f]+) pte2=(0x[0-9a-f]+) tbl1=(0x[0-9a-f]+)")
    re3 = re.compile(r"GDBWALK\[(\w+)\] a1=(0x[0-9a-f]+) pte1=(0x[0-9a-f]+) tbl0=(0x[0-9a-f]+)")
    re4 = re.compile(r"GDBWALK\[(\w+)\] a0=(0x[0-9a-f]+) pte0=(0x[0-9a-f]+) flags=(0x[0-9a-f]+) leaf_ppn=(0x[0-9a-f]+) pa=(0x[0-9a-f]+)")
    gdb = {}
    for line in lines:
        for rx, kind in ((re1, 1), (re2, 2), (re3, 3), (re4, 4)):
            mm = rx.search(line)
            if not mm:
                continue
            tag = mm.group(1)
            d = gdb.setdefault(tag, {})
            if kind == 1:
                d.update({"va": parse_hex(mm.group(2)), "vpn2": int(mm.group(3)), "vpn1": int(mm.group(4)),
                          "vpn0": int(mm.group(5)), "off": parse_hex(mm.group(6))})
            elif kind == 2:
                d.update({"a2": parse_hex(mm.group(2)), "pte2": parse_hex(mm.group(3)), "tbl1": parse_hex(mm.group(4))})
            elif kind == 3:
                d.update({"a1": parse_hex(mm.group(2)), "pte1": parse_hex(mm.group(3)), "tbl0": parse_hex(mm.group(4))})
            else:
                d.update({"a0": parse_hex(mm.group(2)), "pte0": parse_hex(mm.group(3)), "flags": parse_hex(mm.group(4)),
                          "leaf_ppn": parse_hex(mm.group(5)), "pa": parse_hex(mm.group(6))})
            break
    c.check("gdbwalk_three_targets", set(gdb) == set(EXPECTED), "tags=%s" % sorted(gdb))

    hand_by_tag = {w["label"]: w for w in hand["walks"]}
    c.check("handwalk_three_targets", set(hand_by_tag) == set(EXPECTED))
    c.check("handwalk_all_match_flag", hand.get("all_match_gdb") is True)
    c.check("handwalk_satp", hand["satp"]["satp"] == usatp)
    c.check("handwalk_root", hand["satp"]["root_pa"] == root_pa)
    c.check("handlog_result_line", "HAND_RESULT all_match=yes walks=3" in handlog)
    c.check("handlog_exit_line", handlog.rstrip().splitlines()[-1] == "[exit=0]")

    for tag, exp in EXPECTED.items():
        if tag not in gdb:
            c.check("gdbwalk_" + tag, False, "missing")
            continue
        g = gdb[tag]
        va = exp["va"]
        c.check("gdbwalk_%s_va" % tag, g.get("va") == va, "0x%x" % va)
        vpn2 = (va >> 30) & 0x1FF
        vpn1 = (va >> 21) & 0x1FF
        vpn0 = (va >> 12) & 0x1FF
        off = va & 0xFFF
        c.check("gdbwalk_%s_indices" % tag,
                (g["vpn2"], g["vpn1"], g["vpn0"], g["off"]) == (vpn2, vpn1, vpn0, off),
                "vpn=[%d,%d,%d] off=0x%x" % (vpn2, vpn1, vpn0, off))
        a2 = root_pa + vpn2 * 8
        d2 = decode(g["pte2"])
        c.check("gdbwalk_%s_l2" % tag,
                g["a2"] == a2 and d2["flags"] == 1 and d2["V"] == 1 and g["tbl1"] == (d2["ppn"] << 12),
                "pte2@0x%x=0x%x" % (a2, g["pte2"]))
        a1 = g["tbl1"] + vpn1 * 8
        d1 = decode(g["pte1"])
        c.check("gdbwalk_%s_l1" % tag,
                g["a1"] == a1 and d1["flags"] == 1 and d1["V"] == 1 and g["tbl0"] == (d1["ppn"] << 12),
                "pte1@0x%x=0x%x" % (a1, g["pte1"]))
        a0 = g["tbl0"] + vpn0 * 8
        d0 = decode(g["pte0"])
        pa = (d0["ppn"] << 12) | off
        c.check("gdbwalk_%s_l0_decoded" % tag,
                g["a0"] == a0 and g["flags"] == d0["flags"] and g["leaf_ppn"] == d0["ppn"] and g["pa"] == pa,
                "pte0@0x%x=0x%x pa=0x%x" % (a0, g["pte0"], pa))
        c.check("gdbwalk_%s_leaf_flags" % tag,
                d0["flags"] == exp["flags"] and d0["V"] == 1 and d0["U"] == exp["u"] and
                d0["R"] == exp["r"] and d0["W"] == exp["w"] and d0["X"] == exp["x"] and
                d0["A"] == exp["a"] and d0["D"] == exp["d"] and d0["G"] == 0,
                "flags=0x%03x V=%d R=%d W=%d X=%d U=%d A=%d D=%d" %
                (d0["flags"], d0["V"], d0["R"], d0["W"], d0["X"], d0["U"], d0["A"], d0["D"]))
        for lvl, d in (("pte2", d2), ("pte1", d1), ("pte0", d0)):
            c.check("gdbwalk_%s_%s_reserved_zero" % (tag, lvl), d["reserved"] == 0)

        # hand vs gdb
        h = hand_by_tag.get(tag)
        c.check("handwalk_%s_present" % tag, bool(h))
        if h:
            same = (
                h["va"] == g["va"] and h["vpn2"] == g["vpn2"] and h["vpn1"] == g["vpn1"] and
                h["vpn0"] == g["vpn0"] and h["offset"] == g["off"] and
                h["a2"] == g["a2"] and h["pte2"] == g["pte2"] and h["tbl1"] == g["tbl1"] and
                h["kind2"] == "nonleaf" and h["kind1"] == "nonleaf" and h["kind0"] == "leaf" and
                h["a1"] == g["a1"] and h["pte1"] == g["pte1"] and h["tbl0"] == g["tbl0"] and
                h["a0"] == g["a0"] and h["pte0"] == g["pte0"] and
                h["f0"]["flags"] == g["flags"] and h["f0"]["ppn"] == g["leaf_ppn"] and h["pa"] == g["pa"]
            )
            c.check("handwalk_%s_equals_gdb" % tag, same,
                    "va=0x%x -> pa=0x%x" % (g["va"], g["pa"]))
            c.check("handwalk_%s_match_flag" % tag, h.get("match_gdb") is True)

    # --- trapframe / content cross-checks ---
    m = re.search(r"GDBMARK trapframe_check proc_trapframe=(0x[0-9a-f]+) walked_pa=(0x[0-9a-f]+) equal=(\d)", run_text)
    c.check("marker_trapframe_check", bool(m))
    if m:
        c.check("trapframe_pa_equals_proc_trapframe",
                parse_hex(m.group(1)) == parse_hex(m.group(2)) == trapframe_pa and m.group(3) == "1",
                "0x%x" % trapframe_pa)
    c.check("walked_trapframe_pa_matches_gdbmark",
            gdb.get("trapframe", {}).get("pa") == trapframe_pa)
    c.check("trapframe_content_kernel_satp_and_sp",
            re.search(r"0x[0-9a-f]+:\s+0x8000000000087fff\s+0x0000003fffffc000", run_text) is not None,
            "first two quads of walked TRAPFRAME page")
    c.check("text_page_content_word", "0xe426e822ec061101" in run_text,
            "first 64-bit word at walked sh_text0 PA")
    c.check("stack_top_argv_word", re.search(r"0x[0-9a-f]+ff0:\s+0x0000000000006873", run_text) is not None,
            "0x6873 is little-endian 'sh' near top of walked stack page")

    # --- observations JSON must agree with transcript ---
    c.check("obs_satp", parse_hex(obs["satp"]) == usatp)
    c.check("obs_root", parse_hex(obs["root_pa"]) == root_pa)
    c.check("obs_vas_count", len(obs["vas"]) == 3)

    # --- console log ---
    c.check("console_boot", "xv6 kernel is booting" in console and "init: starting sh" in console)
    c.check("console_shell_ls", "$ ls" in console and "console" in console and "sync" in console,
            "typed ls returned the root directory listing")
    return report(c, rd)


def report(c, rd):
    summary = {"checks_passed": c.passed, "failures": c.failed}
    (rd / "verified-summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if c.failed:
        print("\n%d checks passed, %d FAILED" % (c.passed, len(c.failed)))
        return 1
    print("\nALL %d CHECKS PASSED" % c.passed)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
