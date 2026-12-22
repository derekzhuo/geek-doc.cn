CC ?= gcc
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE

.PHONY: all clean run

all: ma_ptmalloc_arena

ma_ptmalloc_arena: ma_ptmalloc_arena.c
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $< $(LDLIBS) -pthread

run: all
	bash run.sh

clean:
	rm -f ma_ptmalloc_arena
