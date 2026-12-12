VERILATOR ?= verilator
IVERILOG ?= iverilog
VVP ?= vvp
CYCLES ?= 500000
ROUNDS ?= 7

ROOT := $(abspath $(CURDIR))
IV_DIR := $(ROOT)/build/icarus
VLT_DIR := $(ROOT)/build/verilator
VECTORS := $(ROOT)/vectors/pipe_alu_basic.vec

.PHONY: all vectors build functional bench probes validate clean

all: build functional probes bench validate

vectors:
	python3 tools/gen_vectors.py

build: vectors $(IV_DIR)/pipe_alu_tb $(VLT_DIR)/Vpipe_alu_tb

$(IV_DIR)/pipe_alu_tb: rtl/pipe_alu.sv tb/pipe_alu_tb.sv
	mkdir -p $(IV_DIR)
	$(IVERILOG) -g2012 -Wall -o $@ rtl/pipe_alu.sv tb/pipe_alu_tb.sv

$(VLT_DIR)/Vpipe_alu_tb: rtl/pipe_alu.sv tb/pipe_alu_tb.sv
	mkdir -p $(VLT_DIR)
	$(VERILATOR) --binary --timing -Wno-fatal --Mdir $(VLT_DIR) \
	  --top-module pipe_alu_tb -o Vpipe_alu_tb \
	  rtl/pipe_alu.sv tb/pipe_alu_tb.sv

functional: build
	ROUTINE=functional bash tools/run_common.sh

bench: build
	CYCLES=$(CYCLES) ROUNDS=$(ROUNDS) python3 tools/run_bench.py

probes:
	bash tools/run_probes.sh

validate:
	python3 tools/validate.py

clean:
	rm -rf build results/*.log results/*.tsv
