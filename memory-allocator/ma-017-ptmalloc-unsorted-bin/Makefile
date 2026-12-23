CC ?= gcc
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE

all: unsorted_probe

unsorted_probe: unsorted_probe.c
	$(CC) $(CFLAGS) -o $@ $<

clean:
	rm -f unsorted_probe

.PHONY: all clean
