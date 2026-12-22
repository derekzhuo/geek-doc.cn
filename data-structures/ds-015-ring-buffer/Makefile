CC = gcc
CFLAGS = -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic
BUILD = build
SRC = src/ring_buffer.c src/test_ring_buffer.c
HDR = src/ring_buffer.h

.PHONY: test sanitize run clean

test: $(BUILD)/test_native
	./$(BUILD)/test_native

sanitize: $(BUILD)/test_sanitize
	ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
	UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
	./$(BUILD)/test_sanitize

$(BUILD)/test_native: $(SRC) $(HDR)
	mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -Isrc $(SRC) -pthread -o $@

$(BUILD)/test_sanitize: $(SRC) $(HDR)
	mkdir -p $(BUILD)
	$(CC) $(CFLAGS) -g -fno-omit-frame-pointer -fsanitize=address,undefined \
		-Isrc $(SRC) -pthread -o $@

run: test sanitize

clean:
	rm -rf $(BUILD)
