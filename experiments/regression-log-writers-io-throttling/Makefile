CXX ?= g++
CXXFLAGS ?= -O2 -std=c++17 -Wall -Wextra

BIN := bin/worker

all: $(BIN)

$(BIN): cpp/worker.cpp
	mkdir -p bin
	$(CXX) $(CXXFLAGS) $< -o $@

clean:
	rm -rf bin

.PHONY: all clean
