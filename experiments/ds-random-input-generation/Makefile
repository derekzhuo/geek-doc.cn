CXX ?= g++
CXXFLAGS := -std=c++17 -O2 -Wall -Wextra -Werror
BUILD_DIR := build

.PHONY: all test sanitize clean

all: $(BUILD_DIR)/bench

$(BUILD_DIR)/bench: src/bench.cpp | $(BUILD_DIR)
	$(CXX) $(CXXFLAGS) $< -o $@

$(BUILD_DIR):
	mkdir -p $@

test: all
	python3 generate_inputs.py --n 2000 --key-range 2000 --queries 500 \
		--output-dir $(BUILD_DIR)/test-data
	python3 verify_inputs.py --data-dir $(BUILD_DIR)/test-data
	./$(BUILD_DIR)/bench --data-dir $(BUILD_DIR)/test-data \
		--results-dir $(BUILD_DIR)/test-results --rounds 2

sanitize: | $(BUILD_DIR)
	$(CXX) -std=c++17 -O1 -g -Wall -Wextra -Werror \
		-fsanitize=address,undefined -fno-omit-frame-pointer \
		src/bench.cpp -o $(BUILD_DIR)/bench-sanitize
	ASAN_OPTIONS=detect_leaks=1 UBSAN_OPTIONS=halt_on_error=1 \
		./$(BUILD_DIR)/bench-sanitize --data-dir $(BUILD_DIR)/test-data \
		--results-dir $(BUILD_DIR)/sanitize-results --rounds 1

clean:
	rm -rf $(BUILD_DIR)
