CXX ?= g++
CXXFLAGS ?= -O2 -std=c++17 -Wall -Wextra -fno-if-conversion -fno-if-conversion2 -fno-tree-vectorize -fno-tree-slp-vectorize

.PHONY: all clean
all: bin/bench

bin/bench: bench.cpp | bin
	$(CXX) $(CXXFLAGS) bench.cpp -o $@

bin:
	mkdir -p bin

clean:
	rm -rf bin results
