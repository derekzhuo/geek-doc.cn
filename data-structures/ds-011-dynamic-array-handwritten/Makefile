CC ?= gcc
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -Isrc
SANITIZE_FLAGS ?= -g -fno-omit-frame-pointer -fsanitize=address,undefined

BUILD_DIR := build
SOURCES := src/int_array.c src/test_int_array.c

.PHONY: all test sanitize clean

all: $(BUILD_DIR)/int_array_tests

$(BUILD_DIR)/int_array_tests: $(SOURCES) src/int_array.h
	@mkdir -p $(BUILD_DIR)
	$(CC) $(CFLAGS) $(SOURCES) -o $@

test: $(BUILD_DIR)/int_array_tests
	./$(BUILD_DIR)/int_array_tests

sanitize: $(BUILD_DIR)/int_array_tests_sanitize
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
	UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
	./$(BUILD_DIR)/int_array_tests_sanitize

$(BUILD_DIR)/int_array_tests_sanitize: $(SOURCES) src/int_array.h
	@mkdir -p $(BUILD_DIR)
	$(CC) $(CFLAGS) $(SANITIZE_FLAGS) $(SOURCES) -o $@

clean:
	rm -rf $(BUILD_DIR)
