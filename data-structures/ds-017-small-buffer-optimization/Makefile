CXX = g++
CXXFLAGS = -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic
BUILD = build
OBJ = $(BUILD)/small_vec.o
SAN_OBJ = $(BUILD)/small_vec_san.o

.PHONY: test bench sanitize run clean

test: $(BUILD)/test_native
	./$(BUILD)/test_native

bench: $(BUILD)/bench_native
	./$(BUILD)/bench_native

sanitize: $(BUILD)/test_sanitize
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
	UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
	./$(BUILD)/test_sanitize

$(OBJ): src/small_vec.cpp src/small_vec.hpp
	mkdir -p $(BUILD)
	$(CXX) $(CXXFLAGS) -Isrc -c src/small_vec.cpp -o $@

$(SAN_OBJ): src/small_vec.cpp src/small_vec.hpp
	mkdir -p $(BUILD)
	$(CXX) $(CXXFLAGS) -g -fno-omit-frame-pointer -fsanitize=address,undefined \
		-Isrc -c src/small_vec.cpp -o $@

$(BUILD)/test_native: src/test_small_vec.cpp src/small_vec.hpp $(OBJ)
	$(CXX) $(CXXFLAGS) -Isrc src/test_small_vec.cpp $(OBJ) -o $@

$(BUILD)/bench_native: src/bench_small_vec.cpp src/small_vec.hpp $(OBJ)
	$(CXX) $(CXXFLAGS) -Isrc src/bench_small_vec.cpp $(OBJ) -o $@

$(BUILD)/test_sanitize: src/test_small_vec.cpp src/small_vec.hpp $(SAN_OBJ)
	$(CXX) $(CXXFLAGS) -g -fno-omit-frame-pointer -fsanitize=address,undefined \
		-Isrc src/test_small_vec.cpp $(SAN_OBJ) -o $@

run: test bench sanitize

clean:
	rm -rf $(BUILD)
