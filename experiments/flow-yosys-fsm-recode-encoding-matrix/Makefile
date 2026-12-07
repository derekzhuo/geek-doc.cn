.PHONY: all flow noproc metrics gate sim plot clean

all: flow metrics sim

flow:
	bash run-flow.sh

noproc:
	bash run-noproc.sh

metrics:
	bash run-metrics.sh

gate:
	bash gen-gate.sh

sim:
	bash run-sim.sh

plot:
	python3 plot-metrics.py

clean:
	rm -f *.vvp netlist_gate_*.v netlist_sim_*.v map_*.enc raw_*.json metrics-resource.svg
