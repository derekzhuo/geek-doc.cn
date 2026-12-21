CC := gcc
CFLAGS := -std=c17 -O2 -Wall -Wextra -Werror -Wpedantic
LDFLAGS := -pthread

.PHONY: all run clean

all: bench

bench: bench.c
	$(CC) $(CFLAGS) -o $@ $< $(LDFLAGS)

run: bench
	mkdir -p results/raw
	./bench results/raw

clean:
	rm -f bench
