CXX ?= g++
CXXFLAGS ?= -std=c++17 -O2 -Wall -Wextra -Werror -Wpedantic
BUILD := build
SRC := src/bench.cpp
BIN := $(BUILD)/bench

.PHONY: all test sweep clean

all: $(BIN)

$(BIN): $(SRC)
	mkdir -p $(BUILD)
	$(CXX) $(CXXFLAGS) $(SRC) -o $@

test: $(BIN)
	$(BIN) main 5 results/main-5rounds.csv
	$(BIN) sweep 3 results/sweep-3rounds.csv

sweep: $(BIN)
	$(BIN) sweep 3 results/sweep-3rounds.csv

clean:
	rm -rf $(BUILD)
