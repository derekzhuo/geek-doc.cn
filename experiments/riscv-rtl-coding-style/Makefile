# riscv-rtl-coding-style：合规/违例两组模块的 lint 对照实验
# 所有生成物落在 build/，该目录已被 .gitignore 忽略。
IVERILOG  := iverilog
VVP       := vvp
VERILATOR := verilator
BUILD     := build

GOOD_RTL := good/good_packet.sv
BAD_RTL  := bad/bad_packet.sv bad/bad_hold.sv
TB       := tb/tb_good_packet.sv

.PHONY: help lint lint-good lint-bad test clean

help:
	@echo "riscv-rtl-coding-style targets:"
	@echo "  make lint       对 good/ 与 bad/ 分别跑 iverilog -Wall 与 Verilator -Wall"
	@echo "  make lint-good  合规模块双工具 lint，期望零告警"
	@echo "  make lint-bad   违例模块双工具 lint，告警仅作对照，命令前缀减号容忍非零退出"
	@echo "  make test       iverilog/vvp 跑 good_packet 定向测试台"
	@echo "  make clean      删除 build/ 与 Verilator obj_dir/"

lint: lint-good lint-bad

lint-good:
	@mkdir -p $(BUILD)
	$(IVERILOG) -g2012 -Wall -o $(BUILD)/good.vvp $(GOOD_RTL) $(TB)
	$(VERILATOR) --lint-only -Wall --top-module good_packet $(GOOD_RTL)

lint-bad:
	@mkdir -p $(BUILD)
	-$(IVERILOG) -g2012 -Wall -o $(BUILD)/bad.vvp $(BAD_RTL) 2>&1 | tee $(BUILD)/iverilog-bad.log
	-$(VERILATOR) --lint-only -Wall --top-module bad_packet $(BAD_RTL) 2>&1 | tee $(BUILD)/verilator-bad.log

test:
	@mkdir -p $(BUILD)
	$(IVERILOG) -g2012 -Wall -o $(BUILD)/good.vvp $(GOOD_RTL) $(TB)
	$(VVP) $(BUILD)/good.vvp

clean:
	rm -rf $(BUILD) obj_dir
