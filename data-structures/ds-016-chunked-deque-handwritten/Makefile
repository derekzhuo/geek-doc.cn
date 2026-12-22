CC = gcc
CXX = g++
CFLAGS = -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic
CXXFLAGS = -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic
BUILD = build
OBJ = $(BUILD)/chunked_deque.o
SAN_OBJ = $(BUILD)/chunked_deque_san.o

.PHONY: test bench sanitize run clean

test: $(BUILD)/test_native
	./$(BUILD)/test_native

bench: $(BUILD)/bench_native
	./$(BUILD)/bench_native

sanitize: $(BUILD)/test_sanitize
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
	UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
	./$(BUILD)/test_sanitize

$(OBJ): src/chunked_deque.c src/chunked_deque.h
	mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -Isrc -c src/chunked_deque.c -o $@

$(SAN_OBJ): src/chunked_deque.c src/chunked_deque.h
	mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -g -fno-omit-frame-pointer -fsanitize=address,undefined \
		-Isrc -c src/chunked_deque.c -o $@

$(BUILD)/test_native: src/test_chunked_deque.cpp $(OBJ)
	$(CXX) $(CXXFLAGS) -Isrc src/test_chunked_deque.cpp $(OBJ) -o $@

$(BUILD)/bench_native: src/bench_chunked_deque.cpp $(OBJ)
	$(CXX) $(CXXFLAGS) -Isrc src/bench_chunked_deque.cpp $(OBJ) -o $@

$(BUILD)/test_sanitize: src/test_chunked_deque.cpp $(SAN_OBJ)
	$(CXX) $(CXXFLAGS) -g -fno-omit-frame-pointer -fsanitize=address,undefined \
		-Isrc src/test_chunked_deque.cpp $(SAN_OBJ) -o $@

run: test bench sanitize

clean:
	rm -rf $(BUILD)
