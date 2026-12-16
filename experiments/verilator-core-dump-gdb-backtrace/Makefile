SHELL := /bin/bash
VERILATOR ?= verilator
ROOT := $(CURDIR)
COMMON := --cc --exe --top-module top --prefix Vtop \
	$(ROOT)/rtl/top.sv $(ROOT)/tb/verilator_main.cpp $(ROOT)/tb/dpi_tb.cpp

.PHONY: all debug release verify clean

all: debug release

debug:
	mkdir -p build/debug
	$(VERILATOR) $(COMMON) --Mdir $(ROOT)/build/debug/obj \
		-CFLAGS "-g -O0 -fno-omit-frame-pointer" -LDFLAGS "-g"
	$(MAKE) -C build/debug/obj -f Vtop.mk -j 2 \
		OPT_FAST="-O0" OPT_SLOW="-O0" OPT_GLOBAL="-O0"
	cp build/debug/obj/Vtop build/debug/Vtop
	mkdir -p build/stripped
	cp build/debug/Vtop build/stripped/Vtop
	strip --strip-all build/stripped/Vtop

release:
	mkdir -p build/release
	$(VERILATOR) $(COMMON) --Mdir $(ROOT)/build/release/obj \
		-CFLAGS "-g0 -O2" -LDFLAGS "-g0"
	$(MAKE) -C build/release/obj -f Vtop.mk -j 2 \
		OPT_FAST="-O2" OPT_SLOW="-O2" OPT_GLOBAL="-O2"
	cp build/release/obj/Vtop build/release/Vtop

verify: debug release
	mkdir -p results run/debug run/release
	set -o pipefail; bash scripts/verify.sh 2>&1 | tee results/verify.log

clean:
	rm -rf build run/debug run/release
