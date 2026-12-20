CC ?= gcc
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE

.PHONY: all clean run

all: mmap_probe

mmap_probe: src/mmap_probe.c
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $< $(LDLIBS)

run: mmap_probe
	bash scripts/run.sh

clean:
	rm -f mmap_probe
