IVERILOG ?= iverilog
VVP ?= vvp

.PHONY: all build run clean

all: run

build:
	mkdir -p build
	$(IVERILOG) -g2012 -Wall -o build/sim.vvp \
		rtl/cdc_ready_valid.v \
		tb/tb_cdc_ready_valid.sv

run: build
	$(VVP) build/sim.vvp

clean:
	rm -rf build
