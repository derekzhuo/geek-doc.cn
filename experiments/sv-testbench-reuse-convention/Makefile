# sv-testbench-reuse-convention：轻量分层测试平台回归入口
#   make lint               iverilog -Wall 编译 + Verilator --lint-only -Wall
#   make test               iverilog/vvp 依次跑 directed/random/error 三类 SV 用例
#   make test-sv-directed   只跑定向用例
#   make test-sv-random     只跑固定种子约束随机用例
#   make test-sv-error      只跑反压超时与协议错误注入用例
#   make test-vlt           Verilator 编译 C++ 驱动层并跑同一组三类用例
#   make clean              删除 build/ 与 obj_dir/
IVERILOG  ?= iverilog
VVP       ?= vvp
VERILATOR ?= verilator

BUILD   := build
OBJ_DIR := obj_dir
RTL     := rtl/stream_fifo.sv
SV_SRCS := sv/tb_components.sv sv/tb_top.sv
VVP_BIN := $(BUILD)/sv_tb.vvp

.PHONY: help lint test test-sv-directed test-sv-random test-sv-error test-vlt clean

help:
	@echo "sv-testbench-reuse-convention targets:"
	@echo "  make lint               iverilog -Wall 编译 + Verilator lint-only -Wall"
	@echo "  make test               SV 三类用例回归（directed/random/error）"
	@echo "  make test-sv-directed   定向向量用例"
	@echo "  make test-sv-random     固定种子约束随机用例"
	@echo "  make test-sv-error      反压超时与协议错误注入用例"
	@echo "  make test-vlt           Verilator C++ 驱动层三类用例"
	@echo "  make clean              删除 build/ 与 obj_dir/"

$(VVP_BIN): $(RTL) $(SV_SRCS)
	@mkdir -p $(BUILD)
	$(IVERILOG) -g2012 -Wall -o $@ $(RTL) $(SV_SRCS)

lint:
	@mkdir -p $(BUILD)
	$(IVERILOG) -g2012 -Wall -o $(VVP_BIN) $(RTL) $(SV_SRCS)
	$(VERILATOR) --lint-only -Wall --top-module stream_fifo $(RTL)

test-sv-directed: $(VVP_BIN)
	$(VVP) $(VVP_BIN) +TEST=directed

test-sv-random: $(VVP_BIN)
	$(VVP) $(VVP_BIN) +TEST=random

test-sv-error: $(VVP_BIN)
	$(VVP_BIN) +TEST=error

test: test-sv-directed test-sv-random test-sv-error
	@echo "SV_REGRESSION_ALL_DONE"

$(OBJ_DIR)/Vstream_fifo: $(RTL) cpp/tb_top.cpp cpp/stream_agents.h
	$(VERILATOR) --cc --exe --build -Wall --top-module stream_fifo \
		--Mdir $(OBJ_DIR) $(RTL) cpp/tb_top.cpp

test-vlt: $(OBJ_DIR)/Vstream_fifo
	$(OBJ_DIR)/Vstream_fifo directed
	$(OBJ_DIR)/Vstream_fifo random
	$(OBJ_DIR)/Vstream_fifo error
	@echo "VERILATOR_REGRESSION_ALL_DONE"

clean:
	rm -rf $(BUILD) $(OBJ_DIR)
