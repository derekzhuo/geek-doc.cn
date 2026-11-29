SHELL := /bin/bash
IVERILOG ?= iverilog
VVP ?= vvp
BUILD := build
RESULTS := results
RTL := d_latch.sv
TB := tb_d_latch.sv

.PHONY: all run normal fault clean

all: run

$(BUILD) $(RESULTS):
	mkdir -p $@

$(BUILD)/normal.vvp: $(RTL) $(TB) | $(BUILD)
	$(IVERILOG) -g2012 -Wall -s tb_d_latch -o $@ $(RTL) $(TB)

$(BUILD)/fault.vvp: $(RTL) $(TB) | $(BUILD)
	$(IVERILOG) -g2012 -Wall -DBUG_ALWAYS_TRANSPARENT -s tb_d_latch -o $@ $(RTL) $(TB)

normal: $(BUILD)/normal.vvp | $(RESULTS)
	@set -o pipefail; \
	$(VVP) $(BUILD)/normal.vvp +VCD=$(RESULTS)/normal.vcd 2>&1 | tee $(RESULTS)/normal.log; \
	rc=$${PIPESTATUS[0]}; \
	echo "NORMAL_VVP_EXIT_CODE=$$rc" | tee -a $(RESULTS)/normal.log; \
	exit $$rc

fault: $(BUILD)/fault.vvp | $(RESULTS)
	@set +e; set -o pipefail; \
	$(VVP) $(BUILD)/fault.vvp +VCD=$(RESULTS)/fault.vcd 2>&1 | tee $(RESULTS)/fault.log; \
	rc=$${PIPESTATUS[0]}; \
	echo "FAULT_VVP_EXIT_CODE=$$rc" | tee -a $(RESULTS)/fault.log; \
	if [ "$$rc" -eq 0 ]; then \
		echo "FAULT_MUTATION_CAUGHT=no" | tee -a $(RESULTS)/fault.log; \
		exit 1; \
	fi; \
	grep -q "TEST_FAIL" $(RESULTS)/fault.log || exit 1; \
	echo "FAULT_MUTATION_CAUGHT=yes" | tee -a $(RESULTS)/fault.log

run: clean
	@mkdir -p $(BUILD) $(RESULTS)
	@set +e; set -o pipefail; { \
		echo "TOOL_VERSION=$$($(IVERILOG) -V 2>&1 | head -n 1)"; \
		echo "COMMAND=make normal"; \
		$(MAKE) --no-print-directory normal; \
		normal_rc=$$?; \
		echo "NORMAL_MAKE_EXIT_CODE=$$normal_rc"; \
		echo "COMMAND=make fault"; \
		$(MAKE) --no-print-directory fault; \
		fault_rc=$$?; \
		echo "FAULT_MAKE_EXIT_CODE=$$fault_rc"; \
		if [ "$$normal_rc" -eq 0 ] && [ "$$fault_rc" -eq 0 ]; then \
			echo "REGRESSION_PASS normal=0 fault_nonzero_and_caught=yes"; \
			exit 0; \
		else \
			echo "REGRESSION_FAIL normal_make=$$normal_rc fault_make=$$fault_rc"; \
			exit 1; \
		fi; \
	} 2>&1 | tee $(RESULTS)/run1.log; \
	exit $${PIPESTATUS[0]}

clean:
	rm -rf $(BUILD) $(RESULTS)
