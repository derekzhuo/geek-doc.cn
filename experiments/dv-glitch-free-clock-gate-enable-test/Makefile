.PHONY: run normal fault clean

run:
	./run.sh

normal:
	mkdir -p build results
	iverilog -g2012 -Wall -s tb_clock_gate_enable -o build/normal.vvp clock_gates.sv tb_clock_gate_enable.sv
	for scenario in high_fall high_rise high_pulse low_window stable_low; do \
		vvp build/normal.vvp +SCENARIO=$$scenario +VCD=results/$$scenario.vcd | tee results/normal_$$scenario.log || exit $$?; \
	done

fault:
	mkdir -p build results
	iverilog -g2012 -Wall -s tb_clock_gate_enable -o build/normal.vvp clock_gates.sv tb_clock_gate_enable.sv
	@set +e; vvp build/normal.vvp +SCENARIO=high_fall +WRONG_REFERENCE +VCD=results/fault.vcd > results/fault.log 2>&1; rc=$$?; set -e; \
	while IFS= read -r line; do printf '%s\n' "$$line"; done < results/fault.log; \
	if test $$rc -ne 0 && grep -q 'TEST_FAIL' results/fault.log && grep -q 'STRUCT_SUMMARY output=and expected=0 actual=2' results/fault.log; then \
		printf 'FAULT_WRONG_REFERENCE_CAUGHT=yes raw_vvp_exit=%s\n' "$$rc"; \
	else \
		printf 'FAULT_WRONG_REFERENCE_CAUGHT=no raw_vvp_exit=%s\n' "$$rc"; exit 1; \
	fi

clean:
	rm -rf build
