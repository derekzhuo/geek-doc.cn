CC ?= cc
CXX ?= c++
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11
CXXFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c++17

BUILD_DIR := build
C_BIN := $(BUILD_DIR)/01_malloc_free
CXX_BINS := $(BUILD_DIR)/02_new_delete $(BUILD_DIR)/03_pmr_upstream

.PHONY: all run clean

all: $(C_BIN) $(CXX_BINS)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(C_BIN): 01_malloc_free.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) $< -o $@

$(BUILD_DIR)/02_new_delete: 02_new_delete.cpp | $(BUILD_DIR)
	$(CXX) $(CXXFLAGS) $< -o $@

$(BUILD_DIR)/03_pmr_upstream: 03_pmr_upstream.cpp | $(BUILD_DIR)
	$(CXX) $(CXXFLAGS) $< -o $@

run: all
	@for bin in $(C_BIN) $(CXX_BINS); do \
		echo "===== $$bin ====="; \
		./$$bin; \
	done

clean:
	rm -rf $(BUILD_DIR)
