CC ?= gcc
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE

all: fastbin_probe

fastbin_probe: fastbin_probe.c
	$(CC) $(CFLAGS) -o $@ $<

clean:
	rm -f fastbin_probe

.PHONY: all clean
