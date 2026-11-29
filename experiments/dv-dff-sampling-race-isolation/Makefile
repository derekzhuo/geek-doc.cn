SHELL := /bin/sh
IVERILOG ?= iverilog
VVP ?= vvp
TOP := tb_dff_sampling
RTL := dff_sampling.sv
TB := tb_dff_sampling.sv

.PHONY: all normal fault run clean

all: run

build results:
	mkdir -p $@

build/normal.vvp: $(RTL) $(TB) | build
	$(IVERILOG) -g2012 -Wall -s $(TOP) -o $@ $(RTL) $(TB)

build/fault.vvp: $(RTL) $(TB) | build
	$(IVERILOG) -g2012 -Wall -DBUG_SAMPLE_NEGEDGE -s $(TOP) -o $@ $(RTL) $(TB)

normal: build/normal.vvp | results
	@set +e; \
	$(VVP) build/normal.vvp > results/normal.log 2>&1; \
	status=$$?; \
	cat results/normal.log; \
	echo "NORMAL_VVP_EXIT_CODE=$$status"; \
	exit $$status

fault: build/fault.vvp | results
	@set +e; \
	$(VVP) build/fault.vvp > results/fault.log 2>&1; \
	status=$$?; \
	cat results/fault.log; \
	echo "FAULT_VVP_EXIT_CODE=$$status"; \
	if [ $$status -ne 0 ] && grep -q '^TEST_FAIL checks=7 errors=' results/fault.log; then \
		echo "FAULT_MUTATION_CAUGHT=yes"; \
		exit 0; \
	else \
		echo "FAULT_MUTATION_CAUGHT=no"; \
		exit 1; \
	fi

run:
	@./run.sh

clean:
	rm -rf build
