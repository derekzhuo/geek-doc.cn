CC ?= gcc
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11

.PHONY: all clean run

all: usable_size_scan

usable_size_scan: src/usable_size_scan.c
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $< $(LDLIBS)

run:
	bash scripts/run.sh

clean:
	rm -f usable_size_scan
