VERILATOR ?= verilator
CCACHE    ?= ccache
CXX       := $(CCACHE) g++
VFLAGS    := --cc --trace --top-module top -Mdir obj_dir
RTL       := $(wildcard rtl/*.sv)
GEN_SRCS  := $(wildcard obj_dir/V*.cpp)
GEN_OBJS  := $(patsubst obj_dir/%.cpp,build/%.o,$(GEN_SRCS))
USER_OBJS := build/tb_main.o build/checker.o
RT_OBJS   := build/verilated.o build/verilated_vcd_c.o build/verilated_threads.o
VERILATOR_ROOT := $(shell $(VERILATOR) -V | sed -n 's/^[[:space:]]*VERILATOR_ROOT[[:space:]]*=[[:space:]]*//p' | head -1)
CXXFLAGS  := -O2 -std=c++17 -Iobj_dir -Igen -I$(VERILATOR_ROOT)/include -I$(VERILATOR_ROOT)/include/vltstd
BIN       := build/vtop_sim

.PHONY: all verilate smoke clean clean-obj

all: $(BIN)

obj_dir/Vtop.h: $(RTL)
	$(VERILATOR) $(VFLAGS) $(RTL)

verilate: obj_dir/Vtop.h

build:
	mkdir -p build

build/%.o: obj_dir/%.cpp | build obj_dir/Vtop.h
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/tb_main.o: cpp/tb_main.cpp gen/gen_params.h cpp/checker.hpp | build
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/checker.o: cpp/checker.cpp gen/gen_params.h cpp/checker.hpp | build
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/verilated.o: $(VERILATOR_ROOT)/include/verilated.cpp | build
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/verilated_vcd_c.o: $(VERILATOR_ROOT)/include/verilated_vcd_c.cpp | build
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/verilated_threads.o: $(VERILATOR_ROOT)/include/verilated_threads.cpp | build
	$(CXX) $(CXXFLAGS) -c $< -o $@

$(BIN): $(GEN_OBJS) $(USER_OBJS) $(RT_OBJS)
	$(CXX) $(CXXFLAGS) $^ -o $@

smoke: $(BIN)
	./$(BIN)

clean-obj:
	rm -rf build

clean: clean-obj
	rm -rf obj_dir
