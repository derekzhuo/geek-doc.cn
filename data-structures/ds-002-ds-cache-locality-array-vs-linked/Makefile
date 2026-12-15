CC ?= cc
CFLAGS ?= -O2 -std=c17 -Wall -Wextra -Werror -Wpedantic

BUILD := build
BENCH := $(BUILD)/cache_bench
TEST := $(BUILD)/test_cache_locality
CORE := src/cache_locality.c src/cache_locality.h

.PHONY: all test bench analyze overview clean

all: $(BENCH) $(TEST)

$(BUILD):
	mkdir -p $(BUILD)

$(BENCH): src/main.c $(CORE) | $(BUILD)
	$(CC) $(CFLAGS) src/main.c src/cache_locality.c -o $@

$(TEST): src/test_cache_locality.c $(CORE) | $(BUILD)
	$(CC) $(CFLAGS) src/test_cache_locality.c src/cache_locality.c -o $@

test: $(TEST)
	./$(TEST)

bench: $(BENCH)
	bash scripts/run-all.sh

analyze:
	python3 scripts/analyze.py results/raw --results-dir results \
		--plot results/traversal.svg

overview:
	bash scripts/overview.sh results/benchmark.log > results/overview.log

clean:
	rm -rf $(BUILD)
