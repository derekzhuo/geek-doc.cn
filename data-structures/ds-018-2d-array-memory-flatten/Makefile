CXX = g++
CXXFLAGS = -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic
BUILD = build
COMMON_OBJ = $(BUILD)/alloc_counter.o
SAN_OBJ = $(BUILD)/alloc_counter_sanitize.o

.PHONY: test bench sanitize run clean

test: $(BUILD)/test_2d
	./$(BUILD)/test_2d

bench: $(BUILD)/bench_2d
	./$(BUILD)/bench_2d

sanitize: $(BUILD)/test_2d_sanitize
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
	UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
	./$(BUILD)/test_2d_sanitize

$(COMMON_OBJ): src/alloc_counter.cpp src/alloc_counter.hpp
	mkdir -p $(BUILD)
	$(CXX) $(CXXFLAGS) -Isrc -c src/alloc_counter.cpp -o $@

$(SAN_OBJ): src/alloc_counter.cpp src/alloc_counter.hpp
	mkdir -p $(BUILD)
	$(CXX) $(CXXFLAGS) -g -fno-omit-frame-pointer -fsanitize=address,undefined \
		-Isrc -c src/alloc_counter.cpp -o $@

$(BUILD)/test_2d: src/test_2d.cpp src/matrix_common.hpp $(COMMON_OBJ)
	$(CXX) $(CXXFLAGS) -Isrc src/test_2d.cpp $(COMMON_OBJ) -o $@

$(BUILD)/bench_2d: src/bench_2d.cpp src/matrix_common.hpp $(COMMON_OBJ)
	$(CXX) $(CXXFLAGS) -Isrc src/bench_2d.cpp $(COMMON_OBJ) -o $@

$(BUILD)/test_2d_sanitize: src/test_2d.cpp src/matrix_common.hpp $(SAN_OBJ)
	$(CXX) $(CXXFLAGS) -g -fno-omit-frame-pointer -fsanitize=address,undefined \
		-Isrc src/test_2d.cpp $(SAN_OBJ) -o $@

run: test bench sanitize

clean:
	rm -rf $(BUILD)
