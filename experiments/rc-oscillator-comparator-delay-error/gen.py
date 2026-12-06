#!/usr/bin/env python3
"""Generate per-tag ngspice netlists from template.cir."""
import math
import pathlib

LN2 = math.log(2.0)
HERE = pathlib.Path(__file__).parent


def rc_for(delay_s, cap_f=1e-12):
    if delay_s == 0:
        return 1.0  # 1 ohm: RC = 1ps with 1pF, effectively zero delay
    return delay_s / (LN2 * cap_f)


SYM = """Xdb q qd DLY RDEL={RPB} CDEL={CPB}
Bclk clk 0 V={VDD}*V(qd)"""

ASYMR = rc_for(40e-9)
ASYMF = rc_for(20e-9)
ASYM = f"""* direction-dependent RC: Rrise={ASYMR:.1f} (40ns), Rfall={ASYMF:.1f} (20ns)
Brc nx 0 I={{-1*(V(q)-V(nx))/(V(q)*{ASYMR:.1f}+(1-V(q))*{ASYMF:.1f})}}
Cb nx 0 1p
Bqd qd 0 V=0.5*(1+tanh(2000*(V(nx)-0.5)))
Bclk clk 0 V={{VDD}}*V(qd)"""

JOBS = [
    # tag, vdd, temp_C, tpc_s, buffer mode
    ("d0",   3.3, 27, 0.0,    "sym0"),
    ("d50",  3.3, 27, 50e-9,  "sym0"),
    ("d100", 3.3, 27, 100e-9, "sym0"),
    ("d200", 3.3, 27, 200e-9, "sym0"),
    ("d500", 3.3, 27, 500e-9, "sym0"),
    ("b30",  3.3, 27, 50e-9,  "sym30"),
    ("basym", 3.3, 27, 50e-9, "asym"),
    ("v25",  2.5, 27, 50e-9,  "sym0"),
    ("v50",  5.0, 27, 50e-9,  "sym0"),
    ("tm40", 3.3, -40, 50e-9, "sym0"),
    ("t85",  3.3, 85, 50e-9,  "sym0"),
]

template = (HERE / "template.cir").read_text()

for tag, vdd, temp, tpc, mode in JOBS:
    rpb = 0.0
    if mode == "sym30":
        rpb = rc_for(30e-9)
    bufnets = ASYM if mode == "asym" else SYM
    out = (template
           .replace("@@TAG@@", tag)
           .replace("@@VDD@@", f"{vdd}")
           .replace("@@TEMP@@", f"{temp}")
           .replace("@@RPC@@", f"{rc_for(tpc):.4f}")
           .replace("@@CPC@@", "1p")
           .replace("@@RPB@@", f"{rpb:.4f}")
           .replace("@@CPB@@", "1p")
           .replace("@@BUFMODE@@", mode)
           .replace("@@BUFNETS@@", bufnets))
    (HERE / f"{tag}.cir").write_text(out)
    print(f"generated {tag}.cir vdd={vdd} temp={temp} tpc={tpc*1e9:g}ns mode={mode}")
