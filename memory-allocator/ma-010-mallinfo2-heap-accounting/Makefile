CC ?= gcc
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE

.PHONY: all clean run

all: ma_mallinfo2_probe

ma_mallinfo2_probe: ma_mallinfo2_probe.c
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $< $(LDLIBS)

run: ma_mallinfo2_probe
	bash run.sh

clean:
	rm -f ma_mallinfo2_probe
