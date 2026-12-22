CXX ?= g++
CXXFLAGS ?= -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic
SANITIZE_FLAGS ?= -O1 -g -fno-omit-frame-pointer -fsanitize=address,undefined

BUILD_DIR := build
RESULTS_DIR := results
SOURCE := src/vector_probe.cpp
BINARY := $(BUILD_DIR)/vector_probe
SANITIZE_BINARY := $(BUILD_DIR)/vector_probe_sanitize

.PHONY: all test sanitize clean

all: $(BINARY)

$(BINARY): $(SOURCE)
	@mkdir -p $(BUILD_DIR)
	$(CXX) $(CXXFLAGS) $(SOURCE) -o $@

$(SANITIZE_BINARY): $(SOURCE)
	@mkdir -p $(BUILD_DIR)
	$(CXX) $(CXXFLAGS) $(SANITIZE_FLAGS) $(SOURCE) -o $@

test: $(BINARY)
	@mkdir -p $(RESULTS_DIR)
	./$(BINARY) int $(BUILD_DIR)/int-growth.csv
	./$(BINARY) layout
	./$(BINARY) values
	./$(BINARY) exceptions

sanitize: $(SANITIZE_BINARY)
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
	UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
	./$(SANITIZE_BINARY) int $(BUILD_DIR)/sanitize-int-growth.csv
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
	UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
	./$(SANITIZE_BINARY) layout
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
	UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
	./$(SANITIZE_BINARY) values
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
	UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
	./$(SANITIZE_BINARY) exceptions

clean:
	rm -rf $(BUILD_DIR)
