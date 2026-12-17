CC ?= gcc
CFLAGS ?= -std=c17 -O2 -Wall -Wextra -Wpedantic

.PHONY: all clean test

all: sim_log

sim_log: sim_log.c
	$(CC) $(CFLAGS) -o $@ $<

test:
	python3 verify.py --results results/raw

clean:
	rm -f sim_log
