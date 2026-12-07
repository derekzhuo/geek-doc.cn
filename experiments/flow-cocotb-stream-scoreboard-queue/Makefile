SIM ?= icarus
TOPLEVEL_LANG ?= verilog

# FAULT_EN=1 时编译故障 DUT（第 8 笔输出取反），默认编译正常 skid buffer
FAULT_EN ?= 0

COMPILE_ARGS += -g2012 -Pstream_dut.FAULT_EN=$(FAULT_EN)

VERILOG_SOURCES += $(PWD)/stream_skid_buf.v $(PWD)/stream_dut.v
TOPLEVEL := stream_dut
COCOTB_TEST_MODULES := test_stream_scoreboard

include $(shell cocotb-config --makefiles)/Makefile.sim
