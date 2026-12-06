#!/usr/bin/env python3
"""Generate ngspice netlists for the 3/5/7-stage ring oscillator comparison.

All three rings use the same inverter subcircuit, the same explicit per-node
load capacitance and the same 3.3V supply: stage count N is the only changed
variable. Two auxiliary single-inverter netlists are generated as well:
  inv_step.cir — sharp step input, characterizes cell tpd / rise / fall
  inv_vtc.cir  — DC transfer sweep, gives single-stage DC gain
plus sanity_dc.cir, a minimal resistor .op check of the DC source path.
"""
import pathlib

HERE = pathlib.Path(__file__).parent

HEADER = """* ring oscillator stage-count comparison, tag=@@TAG@@
* level-1 teaching models, identical inverter cell and per-node load CL.
.param VDD=3.3 CL=20f
.model nmod nmos (level=1 vto=0.7  kp=100u gamma=0.4 phi=0.7 lambda=0.02)
.model pmod pmos (level=1 vto=-0.7 kp=50u  gamma=0.4 phi=0.7 lambda=0.02)
.global vdd
Vdd vdd 0 DC {VDD}
.subckt inv in out
Mp out in vdd vdd pmod W=4u L=1u
Mn out in 0   0   nmod W=2u L=1u
.ends
"""


def ring_netlist(n):
    lines = [HEADER.replace("@@TAG@@", f"ring{n}")]
    for k in range(1, n + 1):
        prev_node = f"n{n}" if k == 1 else f"n{k-1}"
        lines.append(f"X{k} {prev_node} n{k} inv")
        lines.append(f"C{k} n{k} 0 {{CL}}")
    # skip the DC operating point (uic) and start near the metastable point:
    # n1 held low, every other node at VDD/2; regeneration then grows into
    # sustained oscillation instead of relaxing to a latched saturated state
    ics = [".ic v(n1)=0"] + [f".ic v(n{k})=1.65" for k in range(2, n + 1)]
    lines.extend(ics)
    lines.append(".tran 20p 80n 0 20p uic")
    vectors = " ".join(f"v(n{k})" for k in range(1, n + 1)) + " i(Vdd)"
    lines.append(".control")
    lines.append("run")
    lines.append(f"wrdata ring{n}.csv {vectors}")
    lines.append("quit")
    lines.append(".endc")
    lines.append(".end")
    return "\n".join(lines) + "\n"


STEP = HEADER.replace("@@TAG@@", "inv_step") + """
* single inverter driven by a sharp pulse, same load as every ring node
Vin in 0 PULSE(0 {VDD} 5n 10p 10p 18n 40n)
X1 in out inv
Cl out 0 {CL}
.tran 10p 40n 0 10p
.control
run
wrdata inv_step.csv v(in) v(out) i(Vdd)
quit
.endc
.end
"""

VTC = HEADER.replace("@@TAG@@", "inv_vtc") + """
* DC transfer curve of one inverter, same load capacitor (open at DC)
Vin in 0 DC 0
X1 in out inv
Cl out 0 {CL}
.dc Vin 0 3.3 1m
.control
run
wrdata inv_vtc.csv v(in) v(out)
echo "vtc sweep: Vin 0 to 3.3V, 1mV grid, 3301 rows"
echo "vectors written: v(in) v(out) -> inv_vtc.csv"
echo "extraction target: max dc gain and 50 percent switching threshold"
quit
.endc
.end
"""

SLEW = HEADER.replace("@@TAG@@", "inv_slew") + """
* single inverter driven by a 140ps edge, matching the in-ring measured slew;
* same load as every ring node, used for slew-aware tpd characterization
Vin in 0 PULSE(0 {VDD} 5n 140p 140p 18n 40n)
X1 in out inv
Cl out 0 {CL}
.tran 10p 40n 0 10p
.control
run
wrdata inv_slew.csv v(in) v(out) i(Vdd)
quit
.endc
.end
"""

SANITY = """* sanity: independent DC voltage source with resistor, expect I = 3.3V/10k = 330uA
V1 vdd 0 DC 3.3
R1 vdd n1 10k
Vmeas n1 0 DC 0
.op
.end
"""

for n in (3, 5, 7):
    (HERE / f"ring{n}.cir").write_text(ring_netlist(n))
    print(f"generated ring{n}.cir")
(HERE / "inv_step.cir").write_text(STEP)
(HERE / "inv_vtc.cir").write_text(VTC)
(HERE / "inv_slew.cir").write_text(SLEW)
(HERE / "sanity_dc.cir").write_text(SANITY)
print("generated inv_step.cir inv_vtc.cir inv_slew.cir sanity_dc.cir")
