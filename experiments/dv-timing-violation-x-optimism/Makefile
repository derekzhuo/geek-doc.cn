SHELL := /bin/sh
IVERILOG ?= iverilog
VVP ?= vvp
BUILD := .build

.PHONY: all run fault clean

all: run fault

run:
	@mkdir -p $(BUILD) results
	$(IVERILOG) -g2012 -Wall -s tb_timing_models -o $(BUILD)/timing_models.vvp timing_models.sv tb_timing_models.sv
	@set +e; $(VVP) $(BUILD)/timing_models.vvp; rc=$$?; set -e; echo "vvp_run_exit=$$rc"; test $$rc -eq 0

fault:
	@mkdir -p $(BUILD) results
	$(IVERILOG) -g2012 -Wall -s tb_wrong_reference -o $(BUILD)/wrong_reference.vvp timing_models.sv tb_wrong_reference.sv
	@set +e; $(VVP) $(BUILD)/wrong_reference.vvp; rc=$$?; set -e; echo "vvp_fault_exit=$$rc"; if test $$rc -eq 1; then echo "EXPECTED_FAULT confirmed_exit=1"; else echo "FAULT_CHECK_FAIL expected=1 actual=$$rc"; exit 1; fi

clean:
	rm -rf $(BUILD)
