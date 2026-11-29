IVERILOG ?= iverilog
VVP ?= vvp
SIM := build/dv_skew_jitter.vvp
SOURCE := tb_skew_jitter.sv

.PHONY: all run fault clean

all: run fault

$(SIM): $(SOURCE)
	mkdir -p build
	$(IVERILOG) -g2012 -Wall -s tb -o $@ $<

run: $(SIM)
	mkdir -p results
	./run.sh $(SIM)

fault: $(SIM)
	mkdir -p results
	@printf '$ vvp %s +SCENARIO=1 +FAULT=1\n' "$(SIM)" > results/fault.log
	@set +e; $(VVP) $(SIM) +SCENARIO=1 +FAULT=1 >> results/fault.log 2>&1; rc=$$?; set -e; \
	cat results/fault.log; \
	printf 'FAULT_VVP_EXIT_CODE=%d\n' "$$rc" | tee -a results/fault.log; \
	if [ "$$rc" -eq 0 ]; then \
		printf 'EXPECTED_FAULT_CAUGHT=0\n' | tee -a results/fault.log; \
		exit 1; \
	fi; \
	printf 'EXPECTED_FAULT_CAUGHT=1\n' | tee -a results/fault.log

clean:
	rm -rf build
