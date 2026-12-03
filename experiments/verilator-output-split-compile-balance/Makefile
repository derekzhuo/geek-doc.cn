VERILATOR ?= verilator
CXX       ?= g++
J         ?= $(shell nproc)
SPLIT     ?=
VFLAGS    := --cc --top-module top -Mdir obj_dir
ifneq ($(SPLIT),)
VFLAGS    += --output-split $(SPLIT)
endif
RTL       := $(wildcard rtl/*.sv)
GEN_SRCS  := $(wildcard obj_dir/V*.cpp)
GEN_OBJS  := $(patsubst obj_dir/%.cpp,build/%.o,$(GEN_SRCS))
VERILATOR_ROOT := $(shell $(VERILATOR) -V | sed -n 's/^[[:space:]]*VERILATOR_ROOT[[:space:]]*=[[:space:]]*//p' | head -1)
CXXFLAGS  := -O2 -std=c++17 -Iobj_dir -I$(VERILATOR_ROOT)/include -I$(VERILATOR_ROOT)/include/vltstd
BIN       := build/vtop_sim

.PHONY: all verilate smoke clean distclean incr

all: verilate
	$(MAKE) --no-print-directory $(BIN)

obj_dir/Vtop.h: $(RTL)
	$(VERILATOR) $(VFLAGS) $(RTL)

verilate: obj_dir/Vtop.h

build:
	mkdir -p build

build/%.o: obj_dir/%.cpp | build obj_dir/Vtop.h
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/verilated.o: $(VERILATOR_ROOT)/include/verilated.cpp | build
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/verilated_threads.o: $(VERILATOR_ROOT)/include/verilated_threads.cpp | build
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/tb_main.o: cpp/tb_main.cpp | build obj_dir/Vtop.h
	$(CXX) $(CXXFLAGS) -c $< -o $@

$(BIN): $(GEN_OBJS) build/verilated.o build/verilated_threads.o build/tb_main.o
	$(CXX) $^ -o $@

smoke: $(BIN)
	./$(BIN)

incr: $(BIN)
	@largest=$$(wc -l obj_dir/V*.cpp | sort -n | head -n -1 | tail -1 | awk '{print $$2}'); \
	echo "INCR_TARGET=$$largest"; \
	touch "$$largest"; \
	$(MAKE) --no-print-directory $(BIN)

clean:
	rm -rf build

distclean: clean
	rm -rf obj_dir
