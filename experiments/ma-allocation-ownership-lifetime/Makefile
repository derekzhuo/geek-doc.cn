CC ?= cc
CXX ?= c++
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11
CXXFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c++17

BUILD_DIR := build
TARGETS := $(BUILD_DIR)/malloc_free $(BUILD_DIR)/unique_ptr_ownership $(BUILD_DIR)/pmr_lifetime

.PHONY: all clean

all: $(TARGETS)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(BUILD_DIR)/malloc_free: src/malloc_free.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) $< -o $@

$(BUILD_DIR)/unique_ptr_ownership: src/unique_ptr_ownership.cpp | $(BUILD_DIR)
	$(CXX) $(CXXFLAGS) $< -o $@

$(BUILD_DIR)/pmr_lifetime: src/pmr_lifetime.cpp | $(BUILD_DIR)
	$(CXX) $(CXXFLAGS) $< -o $@

clean:
	rm -rf $(BUILD_DIR)
