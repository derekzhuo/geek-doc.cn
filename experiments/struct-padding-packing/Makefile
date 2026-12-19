CC = gcc
CFLAGS ?= -std=c11 -O2 -Wall -Wextra -Wpedantic -Waddress-of-packed-member

.PHONY: all run clean

all: layout

layout: main.c
	$(CC) $(CFLAGS) $< -o $@

run: layout
	./layout

clean:
	rm -f layout
