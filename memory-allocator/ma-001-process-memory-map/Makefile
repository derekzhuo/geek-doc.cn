CC ?= gcc
CFLAGS ?= -O2 -g -Wall -Wextra -Werror -std=c11 -D_GNU_SOURCE

.PHONY: all clean run

all: ma_process_map

ma_process_map: ma_process_map.c
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $< $(LDLIBS)

run: ma_process_map
	./ma_process_map

clean:
	rm -f ma_process_map
