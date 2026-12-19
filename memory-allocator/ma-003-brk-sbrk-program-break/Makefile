CC ?= gcc
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE

.PHONY: all run clean

all: ma_brk_probe

ma_brk_probe: ma_brk_probe.c
	$(CC) $(CFLAGS) -o $@ $<

run: ma_brk_probe
	bash run.sh

clean:
	rm -f ma_brk_probe
