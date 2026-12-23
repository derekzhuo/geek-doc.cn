CC ?= gcc
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE

all: bins_probe

bins_probe: bins_probe.c
	$(CC) $(CFLAGS) -o $@ $<

clean:
	rm -f bins_probe

.PHONY: all clean
