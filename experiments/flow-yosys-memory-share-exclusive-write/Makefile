.PHONY: run flow sim arb winner clean

run: sim

flow:
	bash run-flow.sh

sim:
	bash run-sim.sh

arb:
	bash run-arbitration.sh

winner:
	bash run-winner.sh

clean:
	rm -f netlist_*.v *.vvp merged_debug.v
