.PHONY: run normal fault clean

run:
	@printf '%s\n' '$$ make run'
	@bash run.sh

normal:
	@mkdir -p build results
	iverilog -g2012 -Wall -s tb_setup_sweep -o build/normal.vvp teaching_setup_ff.sv tb_setup_sweep.sv
	vvp build/normal.vvp +VCD=results/normal.vcd

fault:
	@mkdir -p build results
	iverilog -g2012 -Wall -DBUG_IGNORE_SETUP_WINDOW -s tb_setup_sweep -o build/fault.vvp teaching_setup_ff.sv tb_setup_sweep.sv
	@vvp build/fault.vvp +VCD=results/fault.vcd; rc=$$?; test $$rc -eq 1

clean:
	rm -rf build results/*.vcd
