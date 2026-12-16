VERILATOR ?= verilator
CXX ?= g++
BUILD := build
SIM := $(BUILD)/Vtb_top
GEN := $(BUILD)/gen_stim

.PHONY: all clean

all: $(SIM) $(GEN)

$(SIM): rtl/stream_pipe.sv tb/tb_top.sv cpp/stimulus.cpp cpp/tb_main.cpp cpp/generator.hpp
	$(VERILATOR) --cc --exe --build -j 4 --Wall --Wno-fatal --no-timing \
		--top-module tb_top -CFLAGS "-O3 -std=c++17" -Mdir $(BUILD) \
		rtl/stream_pipe.sv tb/tb_top.sv cpp/stimulus.cpp cpp/tb_main.cpp

$(GEN): cpp/gen_stim.cpp cpp/generator.hpp | $(BUILD)
	$(CXX) -Os -std=c++17 -Wall -Wextra -o $@ cpp/gen_stim.cpp

$(BUILD):
	mkdir -p $@

clean:
	rm -rf $(BUILD) tmp
