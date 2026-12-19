.PHONY: sim synth all clean

sim:
	bash scripts/run_sim.sh results/sim.log

synth:
	bash scripts/run_synth.sh results

all: sim synth

clean:
	rm -rf build
