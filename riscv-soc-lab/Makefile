# riscv-soc-lab 统一入口：所有生成物落在 sim/，该目录已被 .gitignore 忽略。
# 先读 `make help` 看可用目标；新增脚本时同步在这里补一行说明。

RTL := rtl/counter.v
TB  := tb/tb_counter.v
BUILD := sim/build

.PHONY: help sim lint synth clean

help:
	@echo "riscv-soc-lab targets:"
	@echo "  make sim    用 iverilog 编译并运行最小 RTL 测试台（产物在 $(BUILD)）"
	@echo "  make lint   用 Verilator 对 RTL 做可综合子集 lint"
	@echo "  make synth  用 Yosys 对 RTL 做一次通用工艺综合冒烟"
	@echo "  make clean  删除 sim/ 下全部生成物"

sim:
	@mkdir -p $(BUILD)
	iverilog -g2012 -o $(BUILD)/tb_counter.vvp $(RTL) $(TB)
	vvp $(BUILD)/tb_counter.vvp

lint:
	@mkdir -p $(BUILD)
	verilator --lint-only -Wall -Wno-DECLFILENAME --top-module counter $(RTL)

synth:
	@mkdir -p $(BUILD)
	yosys -p "read_verilog $(RTL); synth -top counter; stat" -q -l $(BUILD)/synth.log
	@grep -E "Printing statistics|Number of (cells|wires|memories)" $(BUILD)/synth.log | head

clean:
	rm -rf $(BUILD)
