IVERILOG ?= iverilog
VVP ?= vvp

.PHONY: all run fault clean
all: run fault

build:
	mkdir -p build results

build/tb_recovery.vvp: sr_latch_behavioral.v sr_latch_gate.v tb_sr_latch_recovery.sv | build
	$(IVERILOG) -g2012 -Wall -s tb_sr_latch_recovery -o $@ $^

build/tb_wrong.vvp: sr_latch_gate.v tb_wrong_simultaneous_assumption.sv | build
	$(IVERILOG) -g2012 -Wall -s tb_wrong_simultaneous_assumption -o $@ $^

run: build/tb_recovery.vvp
	$(VVP) $<

fault: build/tb_wrong.vvp
	@set +e; $(VVP) $< > results/fault.log 2>&1; rc=$$?; \
	cat results/fault.log; echo "wrong_assumption_exit=$$rc"; \
	test $$rc -eq 1

clean:
	rm -rf build
