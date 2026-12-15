# mini-rv 教学 RISC-V CPU：Lint 与测试入口
# make lint  Verilator 可综合子集检查
# make test  iverilog 编译并运行 tests/ 下全部测试平台
# make clean 清除仿真产物

IVERILOG ?= iverilog
VVP      ?= vvp
VERILATOR ?= verilator

SRC_DIR   := src
TEST_DIR  := tests
BUILD_DIR := build

SRCS := $(wildcard $(SRC_DIR)/*.v)
TBS  := $(wildcard $(TEST_DIR)/*_tb.v)
VVP_TARGETS := $(patsubst $(TEST_DIR)/%_tb.v,$(BUILD_DIR)/%.vvp,$(TBS))

.PHONY: all lint test clean

all: test

lint:
	@mkdir -p $(BUILD_DIR)
	@for f in $(SRCS); do \
	  echo "== lint $$f"; \
	  $(VERILATOR) --lint-only --top-module mini_rv_smoke "$$f" || exit 1; \
	done
	@echo "lint: no warnings/errors"

$(BUILD_DIR)/%.vvp: $(TEST_DIR)/%_tb.v $(SRCS)
	@mkdir -p $(BUILD_DIR)
	$(IVERILOG) -g2012 -o $@ $(SRCS) $<

test: $(VVP_TARGETS)
	@for t in $(VVP_TARGETS); do \
	  echo "== run $$t"; \
	  $(VVP) $$t || exit 1; \
	done

clean:
	rm -rf $(BUILD_DIR)
