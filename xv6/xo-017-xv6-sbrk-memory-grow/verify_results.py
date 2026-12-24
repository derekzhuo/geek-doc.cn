#!/usr/bin/env python3
"""XO-017 offline verification: check sbrkprobe.log against the source-level model
of sys_sbrk / growproc / uvmalloc / uvmdealloc / vmfault (xv6-riscv fa2ddcb7ca87)."""
import re
import sys
from pathlib import Path

PAGE = 4096
MIB = 1024 * 1024
C1_KEYS = ["c", "e", "l", "s", "z", "fail", "lw", "ll", "g", "gl", "ga"]
C2_KEYS = ["uv", "pa", "kf", "mf", "rbp", "dc", "dn", "dp", "fp", "ff"]
KEYS = C1_KEYS + C2_KEYS


class Checker:
    def __init__(self):
        self.checks = 0
        self.errors = []

    def chk(self, cond, msg):
        self.checks += 1
        if not cond:
            self.errors.append(msg)

    def eq(self, got, exp, msg):
        self.chk(got == exp, f"{msg}: got {got!r} expected {exp!r}")


def parse(path):
    begin = None
    frames = []
    cur = None
    tail = None
    done = False
    for raw in Path(path).read_text(encoding="utf-8").splitlines():
        if raw.startswith("XO017_BEGIN"):
            m = re.match(r"^XO017_BEGIN base=0x([0-9a-fA-F]+) pid=(\d+)$", raw)
            if m:
                begin = {"base": int(m.group(1), 16), "pid": int(m.group(2))}
            continue
        if raw.startswith("XO017_TAILWRITE"):
            m = re.match(r"^XO017_TAILWRITE addr=0x([0-9a-fA-F]+) ok$", raw)
            if m:
                tail = int(m.group(1), 16)
            continue
        if raw.strip() == "XO017_DONE":
            done = True
            continue
        if raw.startswith("XO017_FRAME"):
            m = re.match(
                r"^XO017_FRAME (F\d+) (.*?)(?: ret=(0x[0-9a-fA-F]+|-1))? "
                r"sz=0x([0-9a-fA-F]+)->0x([0-9a-fA-F]+)$",
                raw,
            )
            if not m:
                cur = None
                continue
            ret = m.group(3)
            cur = {
                "tag": m.group(1),
                "op": m.group(2),
                "ret": None if ret is None else (-1 if ret == "-1" else int(ret, 16)),
                "old": int(m.group(4), 16),
                "new": int(m.group(5), 16),
                "cnt": {},
                "L": None,
                "pt": [],
            }
            frames.append(cur)
            continue
        if cur is None:
            continue
        if raw.startswith("  C1 "):
            vals = [int(x) for x in re.findall(r"=(\d+)", raw)]
            if len(vals) != len(C1_KEYS):
                cur = None
                continue
            cur["cnt"].update(dict(zip(C1_KEYS, vals)))
        elif raw.startswith("  C2 "):
            vals = [int(x) for x in re.findall(r"=(\d+)", raw)]
            if len(vals) != len(C2_KEYS):
                cur = None
                continue
            cur["cnt"].update(dict(zip(C2_KEYS, vals)))
        elif raw.startswith("  L "):
            m = re.match(
                r"^  L n=(-?\d+) t=(-?\d+) old=0x([0-9a-fA-F]+) new=0x([0-9a-fA-F]+) "
                r"pages=(\d+) freed=(\d+) fva=0x([0-9a-fA-F]+)$",
                raw,
            )
            if m:
                cur["L"] = {
                    "n": int(m.group(1)),
                    "t": int(m.group(2)),
                    "old": int(m.group(3), 16),
                    "new": int(m.group(4), 16),
                    "pages": int(m.group(5)),
                    "freed": int(m.group(6)),
                    "fva": int(m.group(7), 16),
                }
        elif raw.startswith("  PT "):
            m0 = re.match(r"^  PT 0x([0-9a-fA-F]+) pte=0$", raw)
            if m0:
                cur["pt"].append({"va": int(m0.group(1), 16), "pte": 0})
                continue
            m = re.match(
                r"^  PT 0x([0-9a-fA-F]+) pte=0x([0-9a-fA-F]+) ppn=0x([0-9a-fA-F]+) "
                r"V=(\d) R=(\d) W=(\d) X=(\d) U=(\d) A=(\d) D=(\d)$",
                raw,
            )
            if m:
                cur["pt"].append(
                    {
                        "va": int(m.group(1), 16),
                        "pte": int(m.group(2), 16),
                        "ppn": int(m.group(3), 16),
                        "V": int(m.group(4)),
                        "R": int(m.group(5)),
                        "W": int(m.group(6)),
                        "X": int(m.group(7)),
                        "U": int(m.group(8)),
                        "A": int(m.group(9)),
                        "D": int(m.group(10)),
                    }
                )
    return begin, frames, tail, done


def maintain_invariants(ck, tag, cnt):
    ck.chk(
        cnt["c"] == cnt["e"] + cnt["l"] + cnt["s"],
        f"{tag}: calls != eager+lazy+shrink ({cnt['c']} vs {cnt['e']}+{cnt['l']}+{cnt['s']})",
    )
    ck.chk(
        cnt["g"] == cnt["e"] + cnt["s"],
        f"{tag}: grow_calls != eager+shrink ({cnt['g']} vs {cnt['e']}+{cnt['s']})",
    )
    ck.chk(
        cnt["fail"] == cnt["lw"] + cnt["ll"] + cnt["gl"] + cnt["ga"],
        f"{tag}: sysfail != lazy guards + grow failures",
    )
    ck.chk(
        cnt["kf"] + cnt["mf"] == cnt["ga"],
        f"{tag}: kalloc_fail+map_fail != grow_alloc_fail",
    )
    ck.chk(
        cnt["rbp"] <= cnt["dp"],
        f"{tag}: rollback_pages exceeds dealloc_pages",
    )
    ck.chk(cnt["uv"] >= 1, f"{tag}: uvmalloc_calls vanished")


def main():
    if len(sys.argv) < 2:
        print("usage: verify_results.py <results-dir>", file=sys.stderr)
        sys.exit(2)
    log = Path(sys.argv[1]) / "sbrkprobe.log"
    ck = Checker()
    begin, frames, tail, done = parse(log)

    ck.chk(begin is not None, "missing XO017_BEGIN")
    ck.chk(begin is not None and begin["base"] > 0 and begin["base"] % PAGE == 0,
           "base must be a non-zero page-aligned break")
    ck.chk(done, "missing XO017_DONE")
    ck.eq(len(frames), 17, "frame count")
    if len(frames) != 17 or begin is None:
        report(ck)
        return

    B = begin["base"]
    tags = [f["tag"] for f in frames]
    ck.eq(tags, [f"F{i}" for i in range(17)], "frame tags")

    # ---- F0 baseline ----
    f0 = frames[0]
    ck.eq(f0["op"], "sbrk(0)", "F0 op")
    ck.eq(f0["ret"], B, "F0 ret")
    ck.eq(f0["old"], B, "F0 old sz")
    ck.eq(f0["new"], B, "F0 new sz")
    ck.chk(all(len(f["cnt"]) == len(KEYS) for f in frames), "every frame needs all 21 counters")
    ck.chk(all(f["L"] is not None for f in frames), "every frame needs an L line")
    if any(len(f["cnt"]) != len(KEYS) or f["L"] is None for f in frames):
        report(ck)
        return
    c0 = dict(f0["cnt"])
    ck.eq(c0["l"], 0, "F0 lazy_path")
    ck.eq(c0["s"], 0, "F0 shrink_path")
    ck.eq(c0["e"], c0["c"], "F0 eager_path == calls")
    ck.eq(c0["z"], 1, "F0 zero_req (the probe's opening sbrk(0))")
    ck.eq(c0["fail"], 0, "F0 sysfail")
    ck.eq(c0["pa"], c0["pa"], "F0 pages_alloc baseline")
    ck.chk(c0["uv"] >= 1, "F0 uvmalloc_calls baseline")
    ck.eq(c0["dp"], 0, "F0 dealloc_pages")
    ck.eq(c0["fp"], 0, "F0 fault_pages")
    ck.eq(f0["L"]["n"], 0, "F0 last_n")
    ck.eq(f0["L"]["t"], 1, "F0 last_t (SBRK_EAGER)")
    ck.eq(f0["L"]["old"], B, "F0 L old")
    ck.eq(f0["L"]["new"], B, "F0 L new")
    ck.eq(f0["L"]["pages"], 0, "F0 L pages")
    ck.eq(f0["L"]["freed"], 0, "F0 L freed")
    ck.eq(f0["L"]["fva"], 0, "F0 L fva")
    maintain_invariants(ck, "F0", c0)

    # ---- per-frame model (relative to previous frame) ----
    # delta overrides per frame; F14's page counts are measured, not fixed.
    DELTAS = {
        "F1": {"c": 1, "e": 1, "g": 1, "uv": 1, "pa": 1},
        "F2": {"c": 1, "e": 1, "g": 1, "uv": 1, "pa": 1},
        "F3": {"c": 1, "e": 1, "g": 1, "uv": 1, "pa": 0},
        "F4": {"c": 1, "e": 1, "z": 1, "g": 1},
        "F5": {"c": 1, "s": 1, "g": 1, "dc": 1, "dn": 1},
        "F6": {"c": 1, "s": 1, "g": 1, "dc": 1, "dp": 1},
        "F7": {"c": 1, "s": 1, "g": 1, "dc": 1, "dp": 1},
        "F8": {"c": 1, "s": 1, "g": 1, "dc": 1, "dn": 1},
        "F9": {"c": 1, "e": 1, "g": 1, "uv": 1, "pa": 0},
        "F10": {"c": 1, "l": 1},
        "F11": {"fp": 2},
        "F12": {"c": 1, "s": 1, "g": 1, "dc": 1, "dp": 1},
        "F13": {"c": 1, "e": 1, "g": 1, "uv": 1, "pa": 16384},
        "F14": None,  # special: OOM rollback
        "F15": {"c": 1, "s": 1, "g": 1, "dc": 1, "dp": 16384},
        "F16": {"c": 1, "s": 1, "g": 1, "dc": 1, "dp": 1},
    }
    # expected sz after each frame
    BIG = 64 * MIB
    SZ = {
        "F1": B + 4096,
        "F2": B + 4096 + 100,
        "F3": B + 4096 + 200,
        "F4": B + 4096 + 200,
        "F5": B + 4096 + 100,
        "F6": B + 100,
        "F7": B,
        "F8": B - 1,
        "F9": B,
        "F10": B + 8192,
        "F11": B + 8192,
        "F12": B + 4096,
        "F13": B + 4096 + BIG,
        "F14": B + 4096 + BIG,
        "F15": B + 4096,
        "F16": B,
    }
    # expected last_* per frame (n, t, old, new, ret, pages, freed)
    LAST = {
        "F1": (4096, 1, B, B + 4096, B, 1, 0),
        "F2": (100, 1, B + 4096, B + 4196, B + 4096, 1, 0),
        "F3": (100, 1, B + 4196, B + 4296, B + 4196, 0, 0),
        "F4": (0, 1, B + 4296, B + 4296, B + 4296, 0, 0),
        "F5": (-100, 1, B + 4296, B + 4196, B + 4296, 0, 0),
        "F6": (-4096, 1, B + 4196, B + 100, B + 4196, 0, 1),
        "F7": (-100, 1, B + 100, B, B + 100, 0, 1),
        "F8": (-1, 1, B, B - 1, B, 0, 0),
        "F9": (1, 1, B - 1, B, B - 1, 0, 0),
        "F10": (8192, 2, B, B + 8192, B, 0, 0),
        "F11": (8192, 2, B, B + 8192, B, 0, 0),
        "F12": (-4096, 1, B + 8192, B + 4096, B + 8192, 0, 1),
        "F13": (BIG, 1, B + 4096, B + 4096 + BIG, B + 4096, 16384, 0),
        "F15": (-BIG, 1, B + 4096 + BIG, B + 4096, B + 4096 + BIG, 0, 16384),
        "F16": (-4096, 1, B + 4096, B, B + 4096, 0, 1),
    }
    OPS = {
        "F0": "sbrk(0)", "F1": "sbrk(+4096)", "F2": "sbrk(+100)", "F3": "sbrk(+100)",
        "F4": "sbrk(0)", "F5": "sbrk(-100)", "F6": "sbrk(-4096)", "F7": "sbrk(-100)",
        "F8": "sbrk(-1)", "F9": "sbrk(+1)", "F10": "sbrklazy(+8192)",
        "F11": "touch B,B+4096", "F12": "sbrk(-4096)", "F13": "sbrk(+64MiB)",
        "F14": "sbrk(+120MiB)", "F15": "sbrk(-64MiB)", "F16": "sbrk(-4096)",
    }

    prev = dict(c0)
    oom_m = None
    ck.eq(f0["new"], B, "F0 sz")
    for i in range(1, 17):
        f = frames[i]
        tag = f["tag"]
        cnt = f["cnt"]
        L = f["L"]
        ck.eq(f["op"], OPS[tag], f"{tag} op")
        ck.eq(f["new"], SZ[tag], f"{tag} sz after")
        ck.eq(f["old"], prev and (frames[i - 1]["new"]), f"{tag} sz before")
        if tag != "F11":  # F11 runs no syscall: L still describes F10
            ck.eq(L["old"], f["old"], f"{tag} L.old == frame old")
            ck.eq(L["new"], f["new"], f"{tag} L.new == frame new")

        if tag == "F11":
            # touch triggers two lazy faults; no syscall ran, so last_* stays at F10
            ck.chk(f["ret"] is None, "F11 has no ret field")
            exp = dict(prev)
            exp["fp"] = prev["fp"] + 2
            ck.eq(L["fva"], B + 4096, "F11 last_fault_va")
        elif tag == "F14":
            M = cnt["pa"] - prev["pa"]
            oom_m = M
            exp = dict(prev)
            exp.update({"c": prev["c"] + 1, "e": prev["e"] + 1, "g": prev["g"] + 1,
                        "uv": prev["uv"] + 1, "ga": prev["ga"] + 1, "kf": prev["kf"] + 1,
                        "fail": prev["fail"] + 1, "pa": prev["pa"] + M,
                        "rbp": prev["rbp"] + M, "dc": prev["dc"] + 1, "dp": prev["dp"] + M})
            ck.eq(f["ret"], -1, "F14 ret")
            ck.chk(M > 15000, f"F14 rollback page count too small: {M}")
            ck.eq(L["pages"], M, "F14 L.pages == pages_alloc delta")
            ck.eq(L["freed"], M, "F14 L.freed == dealloc_pages delta")
            ck.eq(L["old"], B + 4096 + BIG, "F14 L.old")
            ck.eq(L["new"], B + 4096 + BIG, "F14 L.new unchanged")
            ck.eq(L["n"], 120 * MIB, "F14 L.n")
            ck.eq(L["t"], 1, "F14 L.t")
            ck.eq(cnt["mf"] - prev["mf"], 0, "F14 map_fail delta")
            ck.eq(cnt["ff"] - prev["ff"], 0, "F14 fault_fail delta")
        else:
            d = DELTAS[tag]
            exp = dict(prev)
            for k, v in d.items():
                exp[k] = prev[k] + v
            n, t, old, new, ret, pages, freed = LAST[tag]
            ck.eq(L["n"], n, f"{tag} L.n")
            ck.eq(L["t"], t, f"{tag} L.t")
            ck.eq(L["old"], old, f"{tag} L.old")
            ck.eq(L["new"], new, f"{tag} L.new")
            ck.eq(f["ret"], ret, f"{tag} ret")
            ck.eq(L["pages"], pages, f"{tag} L.pages")
            ck.eq(L["freed"], freed, f"{tag} L.freed")

        for k in KEYS:
            ck.eq(cnt[k], exp[k], f"{tag} counter {k}")
        maintain_invariants(ck, tag, cnt)
        prev = cnt

    # ---- F14 OOM rollback relationships ----
    c13 = frames[13]["cnt"]
    c14 = frames[14]["cnt"]
    ck.eq(c14["ga"] - c13["ga"], 1, "F14 grow_alloc_fail delta")
    ck.eq(c14["kf"] - c13["kf"], 1, "F14 kalloc_fail delta")
    ck.eq(c14["fail"] - c13["fail"], 1, "F14 sysfail delta")
    ck.eq(c14["uv"] - c13["uv"], 1, "F14 uvmalloc_calls delta")
    ck.chk(oom_m is not None and oom_m == c14["rbp"] - c13["rbp"],
           "F14 rollback_pages delta == allocated-until-failure")
    ck.eq(c14["pa"] - c13["pa"], c14["rbp"] - c13["rbp"], "F14 net pages_alloc after rollback = 0")
    ck.eq(c14["dp"] - c13["dp"], c14["rbp"] - c13["rbp"], "F14 dealloc_pages delta == rollback")
    ck.eq(c14["dc"] - c13["dc"], 1, "F14 dealloc_calls delta")
    ck.eq(c14["dn"] - c13["dn"], 0, "F14 dealloc_noop delta")

    # ---- global conservation ----
    last = frames[16]["cnt"]
    sum_pages = sum(frames[i]["L"]["pages"] for i in range(1, 17) if frames[i]["tag"] != "F11")
    sum_freed = sum(frames[i]["L"]["freed"] for i in range(1, 17) if frames[i]["tag"] != "F11")
    ck.eq(sum_pages, last["pa"] - c0["pa"], "sum of L.pages == pages_alloc delta")
    ck.eq(sum_freed, last["dp"] - c0["dp"], "sum of L.freed == dealloc_pages delta")
    ck.eq(last["pa"] - c0["pa"], 1 + 1 + 16384 + oom_m, "pages_alloc delta = 1+1+16384+rollback")
    ck.eq(last["dp"] - c0["dp"], 1 + 1 + 1 + oom_m + 16384 + 1, "dealloc_pages delta bookkeeping")
    net = (last["pa"] - c0["pa"]) + (last["fp"] - c0["fp"]) - (last["dp"] - c0["dp"])
    ck.eq(net, 0, "net live heap pages at F16")
    ck.eq(frames[16]["new"], B, "F16 sz back to base")
    ck.eq(last["fp"] - c0["fp"], 2, "fault_pages delta")
    ck.eq(last["ff"] - c0["ff"], 0, "fault_fail delta")
    ck.eq(last["ff"], 0, "fault_fail total")
    ck.eq(last["lw"], 0, "lazy_wrap_fail untouched")
    ck.eq(last["ll"], 0, "lazy_limit_fail untouched")
    ck.eq(last["gl"], 0, "grow_limit_fail untouched")
    ck.eq(last["mf"], 0, "map_fail untouched")
    ck.eq(last["kf"] - c0["kf"], 1, "kalloc_fail delta")
    ck.eq(frames[13]["cnt"]["pa"] - frames[12]["cnt"]["pa"], 16384, "F13 maps 16384 pages")

    # ---- page-table dumps ----
    def ptmap(tag):
        out = {}
        for p in frames[int(tag[1:])]["pt"]:
            out[p["va"]] = p
        return out

    def expect_pt(ck, tag, va, state, ad=None):
        p = ptmap(tag).get(va)
        ck.chk(p is not None, f"{tag} PT dump missing va 0x{va:x}")
        if p is None:
            return
        if state == "zero":
            ck.eq(p["pte"], 0, f"{tag} PT 0x{va:x} should be unmapped")
            return
        ck.chk(p["pte"] != 0, f"{tag} PT 0x{va:x} should be mapped")
        if p["pte"] == 0:
            return
        flags = p["pte"] & 0x3FF
        ck.eq(p["ppn"], p["pte"] >> 10, f"{tag} PT 0x{va:x} ppn == pte>>10")
        ck.chk(p["ppn"] >= 0x80000, f"{tag} PT 0x{va:x} ppn in RAM")
        rebuilt = (p["V"] * 1 + p["R"] * 2 + p["W"] * 4 + p["X"] * 8 + p["U"] * 16
                   + p["A"] * 64 + p["D"] * 128)
        ck.eq(flags, rebuilt, f"{tag} PT 0x{va:x} flag bits match raw pte")
        for k, bit in (("V", 0), ("R", 1), ("W", 2), ("X", 3), ("U", 4), ("A", 6), ("D", 7)):
            ck.eq((p["pte"] >> bit) & 1, p[k], f"{tag} PT 0x{va:x} bit {k}")
        ck.eq((p["V"], p["R"], p["W"], p["X"], p["U"]), (1, 1, 1, 0, 1),
              f"{tag} PT 0x{va:x} V/R/W/X/U pattern")
        if ad is not None:
            ck.eq((p["A"], p["D"]), ad, f"{tag} PT 0x{va:x} A/D bits")

    P1, P2, P3, P4 = B, B + PAGE, B + 2 * PAGE, B + 3 * PAGE
    TAIL = B + PAGE + BIG - PAGE
    # F0: four fresh heap pages, nothing mapped yet
    ck.eq(len(frames[0]["pt"]), 4, "F0 PT count")
    for va in (P1, P2, P3, P4):
        expect_pt(ck, "F0", va, "zero")
    # F1: first page mapped but never touched -> A=0 D=0
    ck.eq(len(frames[1]["pt"]), 3, "F1 PT count")
    expect_pt(ck, "F1", P1, "mapped", (0, 0))
    expect_pt(ck, "F1", P2, "zero")
    expect_pt(ck, "F1", P3, "zero")
    # F2: +100 forces a second page
    ck.eq(len(frames[2]["pt"]), 3, "F2 PT count")
    expect_pt(ck, "F2", P1, "mapped", (0, 0))
    expect_pt(ck, "F2", P2, "mapped", (0, 0))
    expect_pt(ck, "F2", P3, "zero")
    # F3: +100 inside the same page: PTE unchanged
    ck.eq(len(frames[3]["pt"]), 3, "F3 PT count")
    expect_pt(ck, "F3", P1, "mapped", (0, 0))
    expect_pt(ck, "F3", P2, "mapped", (0, 0))
    expect_pt(ck, "F3", P3, "zero")
    ck.eq(ptmap("F3")[P2]["pte"], ptmap("F2")[P2]["pte"], "F3 PTE at B+4096 unchanged")
    ck.eq(ptmap("F3")[P1]["pte"], ptmap("F2")[P1]["pte"], "F3 PTE at B unchanged")
    # F6: shrink -4096 unmaps P2, keeps P1
    ck.eq(len(frames[6]["pt"]), 3, "F6 PT count")
    expect_pt(ck, "F6", P1, "mapped", (0, 0))
    expect_pt(ck, "F6", P2, "zero")
    expect_pt(ck, "F6", P3, "zero")
    # F7: back to base -> all zero
    ck.eq(len(frames[7]["pt"]), 3, "F7 PT count")
    for va in (P1, P2, P3):
        expect_pt(ck, "F7", va, "zero")
    # F10: lazy grow leaves all three zero
    ck.eq(len(frames[10]["pt"]), 3, "F10 PT count")
    for va in (P1, P2, P3):
        expect_pt(ck, "F10", va, "zero")
    # F11: two touched pages mapped, A/D set; third stays zero
    ck.eq(len(frames[11]["pt"]), 3, "F11 PT count")
    expect_pt(ck, "F11", P1, "mapped", (1, 1))
    expect_pt(ck, "F11", P2, "mapped", (1, 1))
    expect_pt(ck, "F11", P3, "zero")
    # F12: shrink unmaps the fault page at P2, keeps P1
    ck.eq(len(frames[12]["pt"]), 3, "F12 PT count")
    expect_pt(ck, "F12", P1, "mapped", (1, 1))
    expect_pt(ck, "F12", P2, "zero")
    expect_pt(ck, "F12", P3, "zero")
    # F13: tail page mapped and touched by TAILWRITE -> A=1 D=1
    ck.eq(len(frames[13]["pt"]), 1, "F13 PT count")
    expect_pt(ck, "F13", TAIL, "mapped", (1, 1))
    ck.eq(tail, B + PAGE + BIG - 1, "TAILWRITE address")
    # F14: P1 still mapped from F11; P2/P3 mapped fresh by F13 (A=0 D=0); tail alive
    ck.eq(len(frames[14]["pt"]), 4, "F14 PT count")
    expect_pt(ck, "F14", P1, "mapped", (1, 1))
    expect_pt(ck, "F14", P2, "mapped", (0, 0))
    expect_pt(ck, "F14", P3, "mapped", (0, 0))
    expect_pt(ck, "F14", TAIL, "mapped", (1, 1))
    # F15: big shrink frees P2/P3, tail gone, P1 remains
    ck.eq(len(frames[15]["pt"]), 3, "F15 PT count")
    expect_pt(ck, "F15", P1, "mapped", (1, 1))
    expect_pt(ck, "F15", P2, "zero")
    expect_pt(ck, "F15", P3, "zero")
    # F16: last page freed, heap empty again
    ck.eq(len(frames[16]["pt"]), 4, "F16 PT count")
    for va in (P1, P2, P3, P4):
        expect_pt(ck, "F16", va, "zero")

    # ---- physical page reuse (kalloc LIFO freelist) ----
    ck.eq(ptmap("F1")[P1]["ppn"], ptmap("F11")[P1]["ppn"], "P1 physical page reused after free")
    ck.eq(ptmap("F2")[P2]["ppn"], ptmap("F11")[P2]["ppn"], "P2 physical page reused after free")
    ck.eq(ptmap("F2")[P2]["ppn"], ptmap("F14")[P2]["ppn"], "P2 physical page reused by F13")
    ck.eq(ptmap("F11")[P1]["pte"] - ptmap("F1")[P1]["pte"], 0xC0, "A/D bits flipped by touch")
    ck.eq(ptmap("F15")[P1]["ppn"], ptmap("F1")[P1]["ppn"], "P1 page survives big grow/shrink")

    report(ck)


def report(ck):
    for e in ck.errors:
        print("FAIL " + e)
    print(f"checks={ck.checks} errors={len(ck.errors)}")
    sys.exit(1 if ck.errors else 0)


if __name__ == "__main__":
    main()
