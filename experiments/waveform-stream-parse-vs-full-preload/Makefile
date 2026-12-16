CXX ?= g++
CXXFLAGS ?= -O2 -std=c++17 -Wall -Wextra -Wpedantic

.PHONY: all test clean

all: wavequery

wavequery: src/wavequery.cpp
	$(CXX) $(CXXFLAGS) -o $@ $<

test: wavequery
	python3 scripts/functional_checks.py --binary "$(CURDIR)/wavequery" --work /tmp/wavequery-functional

clean:
	rm -f wavequery
