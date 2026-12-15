CXX ?= g++
CXXFLAGS ?= -O2 -std=c++17 -Wall -Wextra -pedantic

.PHONY: all run verify clean

all: build/artifact_writer

build/artifact_writer: src/artifact_writer.cpp
	mkdir -p build
	$(CXX) $(CXXFLAGS) $< -o $@

run: all
	python3 scripts/run_matrix.py --results results/reproduced

verify:
	python3 scripts/verify.py --results results/raw

clean:
	rm -rf build
