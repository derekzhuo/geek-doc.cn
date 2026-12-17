SHELL := /bin/bash
VERILATOR ?= verilator
ROOT := $(CURDIR)
COMMON := --cc --exe --top-module top --prefix Vtop \
	$(ROOT)/rtl/top.sv $(ROOT)/tb/verilator_main.cpp

ASAN_CFLAGS := -g -O1 -fno-omit-frame-pointer -fsanitize=address
ASAN_LDFLAGS := -fsanitize=address
OPT := -O1

.PHONY: all buggy fixed plain verify clean

all: buggy fixed plain

buggy:
	mkdir -p build/buggy
	$(VERILATOR) $(COMMON) $(ROOT)/tb/dpi_buggy.cpp \
		--Mdir $(ROOT)/build/buggy/obj \
		-CFLAGS "$(ASAN_CFLAGS)" -LDFLAGS "$(ASAN_LDFLAGS)"
	$(MAKE) -C build/buggy/obj -f Vtop.mk -j2 \
		OPT_FAST="$(OPT)" OPT_SLOW="$(OPT)" OPT_GLOBAL="$(OPT)"
	cp build/buggy/obj/Vtop build/buggy/Vtop

fixed:
	mkdir -p build/fixed
	$(VERILATOR) $(COMMON) $(ROOT)/tb/dpi_fixed.cpp \
		--Mdir $(ROOT)/build/fixed/obj \
		-CFLAGS "$(ASAN_CFLAGS)" -LDFLAGS "$(ASAN_LDFLAGS)"
	$(MAKE) -C build/fixed/obj -f Vtop.mk -j2 \
		OPT_FAST="$(OPT)" OPT_SLOW="$(OPT)" OPT_GLOBAL="$(OPT)"
	cp build/fixed/obj/Vtop build/fixed/Vtop

plain:
	mkdir -p build/plain
	$(VERILATOR) $(COMMON) $(ROOT)/tb/dpi_buggy.cpp \
		--Mdir $(ROOT)/build/plain/obj \
		-CFLAGS "-g -O2 -DPLAIN_CONTROL" -LDFLAGS "-g"
	$(MAKE) -C build/plain/obj -f Vtop.mk -j2 \
		OPT_FAST="-O2" OPT_SLOW="-O2" OPT_GLOBAL="-O2"
	cp build/plain/obj/Vtop build/plain/Vtop

verify: all
	mkdir -p results run
	set -o pipefail; bash scripts/verify.sh 2>&1 | tee results/verify.log

clean:
	rm -rf build run
