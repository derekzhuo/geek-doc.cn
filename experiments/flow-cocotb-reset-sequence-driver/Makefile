SIM ?= icarus
TOPLEVEL_LANG ?= verilog

COMPILE_ARGS += -g2012

VERILOG_SOURCES += $(PWD)/sync_counter.v
TOPLEVEL := sync_counter
COCOTB_TEST_MODULES := test_reset_seq

include $(shell cocotb-config --makefiles)/Makefile.sim
