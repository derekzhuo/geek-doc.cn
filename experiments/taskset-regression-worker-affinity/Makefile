CXX ?= g++
CXXFLAGS ?= -O2 -std=c++17 -Wall -Wextra
BIN_DIR := bin

WORKER_BIN := $(BIN_DIR)/worker
STATS_BIN := $(BIN_DIR)/stats

.PHONY: all clean
all: $(WORKER_BIN) $(STATS_BIN)

$(BIN_DIR):
	mkdir -p $@

$(WORKER_BIN): cpp/worker.cpp | $(BIN_DIR)
	$(CXX) $(CXXFLAGS) -o $@ $<

$(STATS_BIN): cpp/stats.cpp | $(BIN_DIR)
	$(CXX) $(CXXFLAGS) -o $@ $<

clean:
	rm -rf $(BIN_DIR)
