#!/usr/bin/env python3
"""解析三档 dump 范围生成的 VCD，核对信号清单、时间戳单调性与关键寄存器终值。

只依赖 Python 3 标准库。用法：
  python3 parse_vcd.py full.vcd dut.vcd single.vcd results
sim 日志约定为 results/sim_<case>.log，其中 SIM_FINISH 行给出参考终值。
"""
import os
import re
import sys

CASES = ["full", "dut", "single"]
SIM_RE = re.compile(
    r"SIM_FINISH cycles=(\d+) count=(\d+) state=(\d+) regA=(\d+) regB=(\d+)"
)
VAR_RE = re.compile(r"^\$var\s+\w+\s+(\d+)\s+(\S+)\s+(\S+?)(?:\s+\[\d+:\d+\])?\s+\$end")
SCOPE_RE = re.compile(r"^\$scope\s+\w+\s+(\S+)\s+\$end")


def parse_vcd(path):
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        text = fh.read()

    var_lines = len(re.findall(r"^\$var", text, flags=re.MULTILINE))
    scope_stack = []
    id_to_path = {}
    all_paths = set()
    path_order = []
    in_header = True
    saw_enddef = "$enddefinitions" in text

    last_time = -1
    time_mono = True
    time_count = 0
    final_value = {}

    for raw in text.splitlines():
        line = raw.strip()
        if in_header:
            m_sco = SCOPE_RE.match(line)
            if m_sco:
                scope_stack.append(m_sco.group(1))
                continue
            if line.startswith("$upscope"):
                if scope_stack:
                    scope_stack.pop()
                continue
            m_var = VAR_RE.match(line)
            if m_var:
                _width, ident, name = m_var.groups()
                full = ".".join(scope_stack + [name])
                all_paths.add(full)
                # 同一 id 可能有多个 $var 别名（端口与连线合并），只保留首个全路径
                if ident not in id_to_path:
                    id_to_path[ident] = full
                    path_order.append(full)
                continue
            if line.startswith("$enddefinitions"):
                in_header = False
            continue

        if line.startswith("#"):
            t = int(line[1:])
            if t < last_time:
                time_mono = False
            last_time = t
            time_count += 1
        elif line.startswith(("b", "B")):
            payload, _, ident = line.partition(" ")
            final_value[ident] = payload[1:]
        elif line and line[0] in "01xzXZ" and len(line) >= 2:
            final_value[line[1:]] = line[0]

    return {
        "var_lines": var_lines,
        "unique_ids": len(id_to_path),
        "paths": all_paths,
        "id_to_path": id_to_path,
        "final_value": final_value,
        "time_mono": time_mono,
        "time_count": time_count,
        "saw_enddef": saw_enddef,
    }


def read_sim_ref(results_dir, case):
    log = os.path.join(results_dir, f"sim_{case}.log")
    with open(log, "r", encoding="utf-8") as fh:
        for line in fh:
            m = SIM_RE.search(line)
            if m:
                _cycles, count, state, rega, regb = (int(x) for x in m.groups())
                return {"count": count, "state": state, "regA": rega, "regB": regb}
    raise RuntimeError(f"SIM_FINISH not found in {log}")


def decode_int(bits):
    if not bits or any(c in "xzXZ" for c in bits):
        return None
    return int(bits, 2)


def final_by_name(parsed, suffix):
    for ident, path in parsed["id_to_path"].items():
        if path.endswith(suffix):
            return decode_int(parsed["final_value"].get(ident, ""))
    return None


EXPECT = {
    # iverilog 12.0 仍保留 u_sub 作用域，但其信号与父层端口复用同一 id；
    # full 档子模块输出在 TB 层另有连线名 tb.valid_d。
    "full": {
        "present": ["tb.clk", "tb.valid", "tb.u_dut.count",
                    "tb.u_dut.state", "tb.u_dut.regA",
                    "tb.u_dut.u_sub.q", "tb.valid_d"],
        "absent": [],
        "check_regs": ["count", "state", "regA", "regB"],
    },
    "dut": {
        "present": ["tb.u_dut.count", "tb.u_dut.state",
                    "tb.u_dut.regA", "tb.u_dut.valid_d",
                    "tb.u_dut.u_sub.q"],
        "absent": ["tb.clk", "tb.valid", "tb.ready", "tb.rst_n"],
        "check_regs": ["count", "state", "regA", "regB"],
    },
    "single": {
        "present": ["tb.u_dut.regA"],
        "absent": ["tb.u_dut.count", "tb.u_dut.state", "tb.clk",
                   "tb.u_dut.valid_d"],
        "check_regs": ["regA"],
        "var_lines_exact": 1,
    },
}


def main(vcd_paths, results_dir):
    failures = 0
    for case, vcd in zip(CASES, vcd_paths):
        parsed = parse_vcd(vcd)
        bytes_n = os.path.getsize(vcd)
        ref = read_sim_ref(results_dir, case)
        spec = EXPECT[case]
        print(f"== case={case} file={vcd}")
        print(f"METRICS case={case} var_lines={parsed['var_lines']} "
              f"unique_ids={parsed['unique_ids']} bytes={bytes_n} "
              f"timestamps={parsed['time_count']}")

        if not parsed["saw_enddef"]:
            failures += 1
            print("FAIL missing $enddefinitions")
        if not parsed["time_mono"]:
            failures += 1
            print("FAIL timestamps not monotonic")
        if parsed["time_count"] == 0:
            failures += 1
            print("FAIL no timestamp recorded")

        for p in spec["present"]:
            if p not in parsed["paths"]:
                failures += 1
                print(f"FAIL expected signal absent: {p}")
        for p in spec["absent"]:
            if p in parsed["paths"]:
                failures += 1
                print(f"FAIL unexpected signal present: {p}")

        if "var_lines_exact" in spec:
            if parsed["var_lines"] != spec["var_lines_exact"]:
                failures += 1
                print(f"FAIL var_lines={parsed['var_lines']} "
                      f"expected {spec['var_lines_exact']}")

        for reg in spec["check_regs"]:
            got = final_by_name(parsed, f".{reg}")
            want = ref[reg]
            if got is None:
                failures += 1
                print(f"FAIL {reg} not decodable in VCD")
            elif got != want:
                failures += 1
                print(f"FAIL {reg} vcd={got} sim_ref={want}")
            else:
                print(f"PASS {reg} final={got} matches simulation reference")

        for p in sorted(parsed["paths"]):
            print(f"SCOPE case={case} path={p}")

    print(f"SUMMARY failures={failures}")
    if failures:
        sys.exit(1)
    print("ALL_SCOPE_EXPECTATIONS_PASSED")


if __name__ == "__main__":
    main(sys.argv[1:4], sys.argv[4])
