#!/usr/bin/env python3
"""Pure-arithmetic Sv39 walk from observed satp / PTE words.

The numbers (satp and the three raw PTE words of each VA) are read by gdb in
gdb_walk_session.py.  This script does not talk to QEMU or gdb: it recomputes
the sv39 encoding with shifts and masks only, prints the chain step by step,
and compares every intermediate address and value with the gdb observation.
"""

import argparse
import json
import sys
from pathlib import Path

PPN_MASK_44 = (1 << 44) - 1
VPN_MASK = 0x1FF
OFFSET_MASK = 0xFFF
FLAGS_MASK = 0x3FF


def pte_fields(pte):
    return {
        "flags": pte & FLAGS_MASK,
        "V": (pte >> 0) & 1,
        "R": (pte >> 1) & 1,
        "W": (pte >> 2) & 1,
        "X": (pte >> 3) & 1,
        "U": (pte >> 4) & 1,
        "G": (pte >> 5) & 1,
        "A": (pte >> 6) & 1,
        "D": (pte >> 7) & 1,
        "RSW": (pte >> 8) & 0x3,
        "ppn": (pte >> 10) & PPN_MASK_44,
        "reserved": pte >> 54,
    }


def kind_of(f):
    if f["V"] == 0:
        return "invalid(V=0)"
    if f["W"] == 1 and f["R"] == 0:
        return "invalid(W=1,R=0)"
    if f["R"] == 0 and f["X"] == 0:
        return "nonleaf"
    return "leaf"


def fmt_flags(f):
    return (
        f"flags=0x{f['flags']:03x} V={f['V']} R={f['R']} W={f['W']} X={f['X']} "
        f"U={f['U']} G={f['G']} A={f['A']} D={f['D']} RSW={f['RSW']}"
    )


def walk_one(satp_info, entry):
    va = int(entry["va"], 16)
    vpn2 = (va >> 30) & VPN_MASK
    vpn1 = (va >> 21) & VPN_MASK
    vpn0 = (va >> 12) & VPN_MASK
    off = va & OFFSET_MASK
    a2 = satp_info["root_pa"] + vpn2 * 8
    pte2 = int(entry["pte2"], 16)
    f2 = pte_fields(pte2)
    tbl1 = f2["ppn"] << 12
    a1 = tbl1 + vpn1 * 8
    pte1 = int(entry["pte1"], 16)
    f1 = pte_fields(pte1)
    tbl0 = f1["ppn"] << 12
    a0 = tbl0 + vpn0 * 8
    pte0 = int(entry["pte0"], 16)
    f0 = pte_fields(pte0)
    leaf_pa_page = f0["ppn"] << 12
    pa = leaf_pa_page | off
    return {
        "label": entry["label"],
        "va": va,
        "vpn2": vpn2,
        "vpn1": vpn1,
        "vpn0": vpn0,
        "offset": off,
        "a2": a2,
        "pte2": pte2,
        "f2": f2,
        "kind2": kind_of(f2),
        "tbl1": tbl1,
        "a1": a1,
        "pte1": pte1,
        "f1": f1,
        "kind1": kind_of(f1),
        "tbl0": tbl0,
        "a0": a0,
        "pte0": pte0,
        "f0": f0,
        "kind0": kind_of(f0),
        "leaf_pa_page": leaf_pa_page,
        "pa": pa,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--observations", required=True)
    parser.add_argument("--out", default=None)
    parser.add_argument("--json", default=None)
    args = parser.parse_args()

    cmdline = "python3 handwalk.py --observations %s --out %s --json %s" % (
        args.observations, args.out, args.json
    )
    obs = json.loads(Path(args.observations).read_text(encoding="utf-8"))
    satp = int(obs["satp"], 16)
    satp_info = {
        "satp": satp,
        "mode": satp >> 60,
        "asid": (satp >> 44) & 0xFFFF,
        "ppn": satp & PPN_MASK_44,
        "root_pa": (satp & PPN_MASK_44) << 12,
    }

    lines = ["$ " + cmdline]
    lines.append(
        "HAND satp=0x%016x mode=0x%x asid=0x%x ppn=0x%x root_pa=0x%x"
        % (satp, satp_info["mode"], satp_info["asid"], satp_info["ppn"], satp_info["root_pa"])
    )

    walks = []
    all_match = True
    for entry in obs["vas"]:
        w = walk_one(satp_info, entry)
        walks.append(w)
        # compare with what gdb printed
        obs_pairs = [
            ("va", w["va"], int(entry["va"], 16)),
            ("vpn2", w["vpn2"], entry["vpn2"]),
            ("vpn1", w["vpn1"], entry["vpn1"]),
            ("vpn0", w["vpn0"], entry["vpn0"]),
            ("offset", w["offset"], int(entry["off"], 16)),
            ("a2", w["a2"], int(entry["a2"], 16)),
            ("pte2", w["pte2"], int(entry["pte2"], 16)),
            ("tbl1", w["tbl1"], int(entry["tbl1_gdb"], 16)),
            ("a1", w["a1"], int(entry["a1"], 16)),
            ("pte1", w["pte1"], int(entry["pte1"], 16)),
            ("tbl0", w["tbl0"], int(entry["tbl0_gdb"], 16)),
            ("a0", w["a0"], int(entry["a0"], 16)),
            ("pte0", w["pte0"], int(entry["pte0"], 16)),
            ("flags", w["f0"]["flags"], int(entry["flags_gdb"], 16)),
            ("leaf_ppn", w["f0"]["ppn"], int(entry["leaf_ppn_gdb"], 16)),
            ("pa", w["pa"], int(entry["pa_gdb"], 16)),
        ]
        mism = [name for name, mine, theirs in obs_pairs if mine != theirs]
        if mism:
            all_match = False
        w["match_gdb"] = not mism
        w["mismatches"] = mism

        lbl = w["label"]
        lines.append(
            "HAND[%s] va=0x%x vpn2=%d vpn1=%d vpn0=%d offset=0x%x"
            % (lbl, w["va"], w["vpn2"], w["vpn1"], w["vpn0"], w["offset"])
        )
        lines.append(
            "HAND[%s] L2 table=0x%x slot=%d addr=0x%x pte=0x%x %s ppn=0x%x kind=%s next=0x%x match=%s"
            % (lbl, satp_info["root_pa"], w["vpn2"], w["a2"], w["pte2"], fmt_flags(w["f2"]),
               w["f2"]["ppn"], w["kind2"], w["tbl1"], "yes" if w["match_gdb"] else "no")
        )
        lines.append(
            "HAND[%s] L1 table=0x%x slot=%d addr=0x%x pte=0x%x %s ppn=0x%x kind=%s next=0x%x match=%s"
            % (lbl, w["tbl1"], w["vpn1"], w["a1"], w["pte1"], fmt_flags(w["f1"]),
               w["f1"]["ppn"], w["kind1"], w["tbl0"], "yes" if w["match_gdb"] else "no")
        )
        lines.append(
            "HAND[%s] L0 table=0x%x slot=%d addr=0x%x pte=0x%x %s ppn=0x%x kind=%s pa=0x%x match=%s"
            % (lbl, w["tbl0"], w["vpn0"], w["a0"], w["pte0"], fmt_flags(w["f0"]),
               w["f0"]["ppn"], w["kind0"], w["pa"], "yes" if w["match_gdb"] else "no")
        )

    lines.append("HAND_RESULT all_match=%s walks=%d" % ("yes" if all_match else "no", len(walks)))
    lines.append("[exit=0]")
    text = "\n".join(lines) + "\n"
    sys.stdout.write(text)
    if args.out:
        Path(args.out).write_text(text, encoding="utf-8")
    if args.json:
        out_obj = {
            "satp": satp_info,
            "walks": [dict(w) for w in walks],
            "all_match_gdb": all_match,
        }
        Path(args.json).write_text(json.dumps(out_obj, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return 0 if all_match else 1


if __name__ == "__main__":
    raise SystemExit(main())
