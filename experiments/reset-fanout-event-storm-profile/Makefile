VERILATOR ?= verilator
N         ?= 16384
ROOT      := $(abspath .)
CXXFLAGS  := -std=c++17 -O2

.PHONY: all run bench validate clean

all: obj_dir/Vtop

obj_dir/Vtop: rtl/top.sv cpp/tb_top.cpp
	mkdir -p obj_dir
	$(VERILATOR) --cc --exe --build -O2 -Wno-fatal -Mdir obj_dir --top-module top \
	  -GN=$(N) -CFLAGS "$(CXXFLAGS)" rtl/top.sv cpp/tb_top.cpp

run: all
	bash run.sh

bench: all
	bash tools/bench.sh $(ROUNDS)
	node tools/summarize.mjs

validate:
	node tools/validate.mjs

clean:
	rm -rf obj_dir
