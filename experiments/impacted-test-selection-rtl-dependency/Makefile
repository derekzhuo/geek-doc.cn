IVERILOG ?= iverilog
VVP ?= vvp
MANIFEST ?= sim/deps.tsv
RUN_REPEAT ?= 5
export RUN_REPEAT

.PHONY: all audit matrix test clean

all: test

audit:
	bash sim/audit-manifest.sh $(MANIFEST)

matrix:
	bash sim/matrix.sh

test:
	bash sim/run-suite.sh $(MANIFEST) tb_alu tb_crc tb_fifo tb_top

clean:
	rm -rf build results
