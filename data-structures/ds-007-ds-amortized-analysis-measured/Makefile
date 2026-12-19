CC ?= cc
CFLAGS ?= -O2 -std=c17 -Wall -Wextra -Werror -Wpedantic
SANFLAGS := -O1 -g -std=c17 -Wall -Wextra -Werror -Wpedantic \
	-fsanitize=address,undefined -fno-omit-frame-pointer

BUILD := build
BENCH := $(BUILD)/amortized_bench
TEST := $(BUILD)/test_dynamic_array
SAN_TEST := $(BUILD)/test_dynamic_array_san
CORE := src/dynamic_array.c src/dynamic_array.h

.PHONY: all test sanitize clean

all: $(BENCH) $(TEST)

$(BUILD):
	mkdir -p $(BUILD)

$(BENCH): src/bench.c $(CORE) | $(BUILD)
	$(CC) $(CFLAGS) src/bench.c src/dynamic_array.c -o $@

$(TEST): src/test_dynamic_array.c $(CORE) | $(BUILD)
	$(CC) $(CFLAGS) src/test_dynamic_array.c src/dynamic_array.c -o $@

$(SAN_TEST): src/test_dynamic_array.c $(CORE) | $(BUILD)
	$(CC) $(SANFLAGS) src/test_dynamic_array.c src/dynamic_array.c -o $@

test: $(TEST)
	./$(TEST)

sanitize: $(SAN_TEST)
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
	UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 ./$(SAN_TEST)

clean:
	rm -rf $(BUILD)
