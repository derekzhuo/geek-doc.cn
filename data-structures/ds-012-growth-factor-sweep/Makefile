CC ?= gcc
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -Isrc
SANITIZE_FLAGS ?= -g -fno-omit-frame-pointer -fsanitize=address,undefined

BUILD_DIR := build
SOURCES := src/growth_array.c src/main.c

.PHONY: all test sweep sanitize run clean

all: $(BUILD_DIR)/growth_sweep

$(BUILD_DIR)/growth_sweep: $(SOURCES) src/growth_array.h
	@mkdir -p $(BUILD_DIR)
	$(CC) $(CFLAGS) $(SOURCES) -o $@

test: $(BUILD_DIR)/growth_sweep
	./$(BUILD_DIR)/growth_sweep --self-test

sweep: $(BUILD_DIR)/growth_sweep
	./$(BUILD_DIR)/growth_sweep

sanitize: $(BUILD_DIR)/growth_sweep_sanitize
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
	UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
	./$(BUILD_DIR)/growth_sweep_sanitize --self-test

$(BUILD_DIR)/growth_sweep_sanitize: $(SOURCES) src/growth_array.h
	@mkdir -p $(BUILD_DIR)
	$(CC) $(CFLAGS) $(SANITIZE_FLAGS) $(SOURCES) -o $@

run:
	bash run.sh

clean:
	rm -rf $(BUILD_DIR)
