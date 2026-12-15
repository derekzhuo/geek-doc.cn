CC ?= cc
PYTHON ?= python3
CFLAGS ?= -O2 -std=c17 -Wall -Wextra -Werror -Wpedantic
CPPFLAGS ?=

BUILD := build
BENCH := $(BUILD)/big_o_bench
TEST := $(BUILD)/test_workloads
COMMON := src/workloads.c src/big_o.h

.PHONY: all test bench analyze overview clean

all: $(BENCH) $(TEST)

$(BUILD):
	mkdir -p $(BUILD)

$(BENCH): src/main.c $(COMMON) | $(BUILD)
	$(CC) $(CPPFLAGS) $(CFLAGS) src/main.c src/workloads.c -o $@ $(LDFLAGS) $(LDLIBS)

$(TEST): src/test_workloads.c $(COMMON) | $(BUILD)
	$(CC) $(CPPFLAGS) $(CFLAGS) src/test_workloads.c src/workloads.c -o $@ $(LDFLAGS) $(LDLIBS)

test: $(TEST)
	./$(TEST)

bench: $(BENCH)
	mkdir -p results
	./$(BENCH) --rounds 5 --target-ms 20 --output results/measurements.csv

analyze:
	$(PYTHON) scripts/analyze.py results/measurements.csv \
		--results-dir results --plot results/growth.svg

overview:
	bash scripts/overview.sh results/benchmark.log > results/overview.log

clean:
	rm -rf $(BUILD)
