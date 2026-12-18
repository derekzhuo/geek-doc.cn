CXX ?= g++
CXXFLAGS ?= -O2 -std=c++20 -Wall -Wextra \
  -fno-if-conversion -fno-if-conversion2 \
  -fno-tree-vectorize -fno-tree-slp-vectorize

MODES := none true-likely true-unlikely false-unlikely

.PHONY: all clean
all: $(addprefix bin/bench-,$(MODES))

bin/bench-none: bench.cpp | bin
	$(CXX) $(CXXFLAGS) -DHINT_MODE=0 bench.cpp -o $@

bin/bench-true-likely: bench.cpp | bin
	$(CXX) $(CXXFLAGS) -DHINT_MODE=1 bench.cpp -o $@

bin/bench-true-unlikely: bench.cpp | bin
	$(CXX) $(CXXFLAGS) -DHINT_MODE=2 bench.cpp -o $@

bin/bench-false-unlikely: bench.cpp | bin
	$(CXX) $(CXXFLAGS) -DHINT_MODE=3 bench.cpp -o $@

bin:
	mkdir -p bin

clean:
	rm -rf bin results
