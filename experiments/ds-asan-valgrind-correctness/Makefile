CC ?= gcc
CPPFLAGS := -Isrc
WARN := -Wall -Wextra -Werror -Wpedantic
COMMON := -std=c11 -g -fno-omit-frame-pointer $(WARN)
O1 := -O1 $(COMMON)
O2 := -O2 $(COMMON)
ASAN := -O1 -g -fno-omit-frame-pointer $(WARN) -fsanitize=address
TEST_SAN := -O1 -g -fno-omit-frame-pointer $(WARN) -fsanitize=address,undefined -fno-sanitize-recover=all

LIB_SRC := src/array.c src/faults.c
MAIN_SRC := src/main.c $(LIB_SRC)
TEST_SRC := src/test_array.c src/array.c

.PHONY: all test valgrind-test clean

all: build build/array_native build/array_asan build/array_release build/test_native build/test_asan

build:
	mkdir -p build results

build/array_native: $(MAIN_SRC) src/array.h src/faults.h
	$(CC) $(CPPFLAGS) $(O1) $(MAIN_SRC) -o $@

build/array_asan: $(MAIN_SRC) src/array.h src/faults.h
	$(CC) $(CPPFLAGS) $(ASAN) $(MAIN_SRC) -o $@

build/array_release: $(MAIN_SRC) src/array.h src/faults.h
	$(CC) $(CPPFLAGS) $(O2) $(MAIN_SRC) -o $@

build/test_native: $(TEST_SRC) src/array.h
	$(CC) $(CPPFLAGS) $(O2) $(TEST_SRC) -o $@

build/test_asan: $(TEST_SRC) src/array.h
	$(CC) $(CPPFLAGS) $(TEST_SAN) $(TEST_SRC) -o $@

test: all
	./build/test_native
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 ./build/test_asan
	./build/array_release bench 10000 >/dev/null

valgrind-test: build/test_native
	valgrind --tool=memcheck --leak-check=full --show-leak-kinds=definite \
		--errors-for-leak-kinds=definite --error-exitcode=99 \
		./build/test_native

clean:
	rm -rf build
