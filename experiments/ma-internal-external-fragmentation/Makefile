CC ?= gcc
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE

.PHONY: all clean

all: fragmentation_probe

fragmentation_probe: src/fragmentation_probe.c
	$(CC) $(CFLAGS) -o $@ $<

clean:
	rm -f fragmentation_probe
