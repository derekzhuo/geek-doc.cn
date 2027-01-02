.PHONY: all sim lint yosys clean

all: sim lint yosys

sim:
	bash run.sh

lint:
	verilator --lint-only -Wall -Wno-fatal -GGAP=4 --top-module reset_sequencer rtl/reset_sequencer.v

yosys:
	yosys -p "read_verilog rtl/reset_sequencer.v; hierarchy -top reset_sequencer; proc; opt; check -assert; stat"

clean:
	rm -rf results/sim_m* results/*.log results/*.vcd
