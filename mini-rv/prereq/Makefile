IVERILOG ?= iverilog
VVP ?= vvp
VERILATOR ?= verilator

BUILD_DIR := build
SRC_DIR := src
TEST_DIR := tests
BAD_DIR := bad

SRCS := $(wildcard $(SRC_DIR)/*.v)

.PHONY: all test lint probe clean

all: test lint

$(BUILD_DIR)/prereq_good.vvp: $(SRCS) $(TEST_DIR)/prereq_good_tb.v
	@mkdir -p $(BUILD_DIR)
	$(IVERILOG) -g2012 -s prereq_good_tb -o $@ $(SRCS) $(TEST_DIR)/prereq_good_tb.v

test: $(BUILD_DIR)/prereq_good.vvp
	$(VVP) $<

lint:
	@mkdir -p $(BUILD_DIR)
	@for f in $(SRCS); do \
	  echo "== lint $$f"; \
	  $(VERILATOR) --lint-only --Wall "$$f" || exit 1; \
	done
	@echo "prereq lint: no warnings/errors"

probe:
	bash scripts/run_negative.sh

clean:
	rm -rf $(BUILD_DIR)
