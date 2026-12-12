VERILATOR ?= verilator
N         := 8
DIV       := 4
HALF      ?= 2000000
ROUNDS    ?= 5
ROOT      := $(abspath .)
CXXFLAGS  := -std=c++17 -O2 -I$(ROOT)/cpp -DN_CONSUMERS=$(N)

RTL_SAMPLER := $(ROOT)/rtl/sampler.sv
RTL_DUPE    := $(ROOT)/rtl/top_dupe.sv
RTL_SHARED  := $(ROOT)/rtl/top_shared.sv
TB_DUPE     := $(ROOT)/cpp/tb_dupe.cpp
TB_SHARED   := $(ROOT)/cpp/tb_shared.cpp

.PHONY: all run bench validate clean

all: obj_dir/dupe/Vtop_dupe obj_dir/dupe_enmm/Vtop_dupe obj_dir/shared/Vtop_shared

obj_dir/dupe/Vtop_dupe: rtl/sampler.sv rtl/top_dupe.sv cpp/tb_dupe.cpp cpp/stim.hpp
	mkdir -p obj_dir/dupe
	$(VERILATOR) --cc --exe --build -O2 -Wno-fatal -Mdir obj_dir/dupe --top-module top_dupe \
	  -GN=$(N) -GDIV=$(DIV) -CFLAGS "$(CXXFLAGS)" \
	  $(RTL_SAMPLER) $(RTL_DUPE) --exe $(TB_DUPE)

obj_dir/dupe_enmm/Vtop_dupe: rtl/sampler.sv rtl/top_dupe.sv cpp/tb_dupe.cpp cpp/stim.hpp
	mkdir -p obj_dir/dupe_enmm
	$(VERILATOR) --cc --exe --build -O2 -Wno-fatal -Mdir obj_dir/dupe_enmm --top-module top_dupe \
	  -GN=$(N) -GDIV=$(DIV) -GEN_MISMATCH=1 -GSHIFT_IDX=0 \
	  -CFLAGS "$(CXXFLAGS) -DEN_MISMATCH_BUILD" \
	  $(RTL_SAMPLER) $(RTL_DUPE) --exe $(TB_DUPE)

obj_dir/shared/Vtop_shared: rtl/sampler.sv rtl/top_shared.sv cpp/tb_shared.cpp cpp/stim.hpp
	mkdir -p obj_dir/shared
	$(VERILATOR) --cc --exe --build -O2 -Wno-fatal -Mdir obj_dir/shared --top-module top_shared \
	  -GN=$(N) -GDIV=$(DIV) -CFLAGS "$(CXXFLAGS)" \
	  $(RTL_SAMPLER) $(RTL_SHARED) --exe $(TB_SHARED)

run: all
	bash run.sh

bench: all
	bash tools/bench.sh $(ROUNDS) $(HALF)
	node tools/summarize.mjs

validate:
	node tools/validate.mjs

clean:
	rm -rf obj_dir results/*.tsv results/*.log results/*.txt
