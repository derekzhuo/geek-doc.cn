# Verilator multi-TU build with an optional precompiled header.
#
#   make PCH=off          baseline: every TU parses sim_pch.hh normally
#   make PCH=on           precompile sim_pch.hh into .gch and force-include it
#   make PCH=on USE_CCACHE=1   wrap g++ with ccache (interaction experiment)
#
# All translation units share identical BASEFLAGS; the only difference between
# the two configurations is the extra -include flag plus the .gch prerequisite.
VERILATOR ?= verilator
PCH       ?= off
USE_CCACHE ?=
J         ?= $(shell nproc)

ifeq ($(USE_CCACHE),1)
LAUNCHER := ccache
else
LAUNCHER :=
endif
CXX := $(LAUNCHER) g++

VFLAGS    := --cc --trace --top-module top -Mdir obj_dir
RTL       := $(wildcard rtl/*.sv)
VERILATOR_ROOT := $(shell $(VERILATOR) -V | sed -n 's/^[[:space:]]*VERILATOR_ROOT[[:space:]]*=[[:space:]]*//p' | head -1)

INCLUDES := -Iobj_dir -Idpi -Icpp -I$(VERILATOR_ROOT)/include -I$(VERILATOR_ROOT)/include/vltstd
BASEFLAGS := -O2 -std=c++17 -Wall $(INCLUDES)

PCH_HDR := dpi/sim_pch.hh
PCH_GCH := $(PCH_HDR).gch
ifeq ($(PCH),on)
CXXFLAGS := $(BASEFLAGS) -include sim_pch.hh
PCH_PREREQ := $(PCH_GCH)
else
CXXFLAGS := $(BASEFLAGS)
PCH_PREREQ :=
endif

GEN_SRCS := $(wildcard obj_dir/V*.cpp)
GEN_OBJS := $(patsubst obj_dir/%.cpp,build/gen/%.o,$(GEN_SRCS))
DPI_SRCS := $(wildcard dpi/dpi_bank*.cpp)
DPI_OBJS := $(patsubst dpi/%.cpp,build/dpi/%.o,$(DPI_SRCS))
USER_OBJS := build/cpp/tb_main.o build/cpp/checker.o
RT_OBJS := build/rt/verilated.o build/rt/verilated_vcd_c.o build/rt/verilated_threads.o
BIN := build/vtop_sim

.PHONY: all verilate smoke clean-obj clean distclean

all: $(BIN)

obj_dir/Vtop.h: $(RTL)
	$(VERILATOR) $(VFLAGS) $(RTL)

verilate: obj_dir/Vtop.h

$(PCH_GCH): $(PCH_HDR) dpi/dpi_common.hh dpi/dpi_bank0.hh dpi/dpi_bank1.hh \
            dpi/dpi_bank2.hh dpi/dpi_bank3.hh dpi/dpi_bank4.hh dpi/dpi_bank5.hh \
            cpp/checker.hpp
	$(CXX) $(BASEFLAGS) -x c++-header $(PCH_HDR) -o $@

build/gen build/dpi build/cpp build/rt:
	mkdir -p $@

build/gen/%.o: obj_dir/%.cpp obj_dir/Vtop.h | build/gen $(PCH_PREREQ)
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/dpi/%.o: dpi/%.cpp dpi/%.hh | build/dpi $(PCH_PREREQ)
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/cpp/tb_main.o: cpp/tb_main.cpp cpp/checker.hpp obj_dir/Vtop.h | build/cpp $(PCH_PREREQ)
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/cpp/checker.o: cpp/checker.cpp cpp/checker.hpp | build/cpp $(PCH_PREREQ)
	$(CXX) $(CXXFLAGS) -c $< -o $@

build/rt/%.o: $(VERILATOR_ROOT)/include/%.cpp | build/rt $(PCH_PREREQ)
	$(CXX) $(CXXFLAGS) -c $< -o $@

$(BIN): $(GEN_OBJS) $(DPI_OBJS) $(USER_OBJS) $(RT_OBJS)
	$(CXX) $(CXXFLAGS) $^ -o $@

smoke: $(BIN)
	./$(BIN)

clean-obj:
	rm -rf build

clean: clean-obj
	rm -rf obj_dir

distclean: clean
	rm -f $(PCH_GCH) *.vcd
