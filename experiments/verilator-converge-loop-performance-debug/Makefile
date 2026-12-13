VERILATOR ?= verilator
N         ?= 16
CYCLES    ?= 200000
ROOT      := $(abspath .)
CXXFLAGS  := -std=c++17 -O2 -I$(ROOT)/cpp -DN_OVERRIDE=$(N)

RTL_LOOP := $(ROOT)/rtl/ring_loop.sv
RTL_FLAT := $(ROOT)/rtl/ring_flat.sv
RTL_CUT  := $(ROOT)/rtl/ring_cut.sv
RTL_OSC  := $(ROOT)/rtl/osc.sv
TB_LOOP  := $(ROOT)/cpp/tb_loop.cpp
TB_FLAT  := $(ROOT)/cpp/tb_flat.cpp
TB_CUT   := $(ROOT)/cpp/tb_cut.cpp
TB_OSC   := $(ROOT)/cpp/tb_osc.cpp

.PHONY: all prof clean

all: obj_dir/loop/Vring_loop obj_dir/flat/Vring_flat obj_dir/cut/Vring_cut obj_dir/osc/Vosc

obj_dir/loop/Vring_loop: $(RTL_LOOP) $(TB_LOOP) cpp/stim.hpp
	mkdir -p obj_dir/loop
	$(VERILATOR) --cc --exe --build -O2 -Wno-fatal -Mdir obj_dir/loop \
	  --top-module ring_loop -GN=$(N) -CFLAGS "$(CXXFLAGS)" \
	  $(RTL_LOOP) $(TB_LOOP)

obj_dir/flat/Vring_flat: $(RTL_FLAT) $(TB_FLAT) cpp/stim.hpp
	mkdir -p obj_dir/flat
	$(VERILATOR) --cc --exe --build -O2 -Wno-fatal -Mdir obj_dir/flat \
	  --top-module ring_flat -GN=$(N) -CFLAGS "$(CXXFLAGS)" \
	  $(RTL_FLAT) $(TB_FLAT)

obj_dir/cut/Vring_cut: $(RTL_CUT) $(TB_CUT) cpp/stim.hpp
	mkdir -p obj_dir/cut
	$(VERILATOR) --cc --exe --build -O2 -Wno-fatal -Mdir obj_dir/cut \
	  --top-module ring_cut -GN=$(N) -CFLAGS "$(CXXFLAGS)" \
	  $(RTL_CUT) $(TB_CUT)

obj_dir/osc/Vosc: $(RTL_OSC) $(TB_OSC)
	mkdir -p obj_dir/osc
	$(VERILATOR) --cc --exe --build -O2 -Wno-fatal -Mdir obj_dir/osc \
	  --top-module osc $(RTL_OSC) $(TB_OSC)

# gprof 剖析构建：-pg 同时传给 verilator 生成代码与 testbench
prof: obj_dir/prof_loop/Vring_loop obj_dir/prof_flat/Vring_flat

obj_dir/prof_loop/Vring_loop: $(RTL_LOOP) $(TB_LOOP) cpp/stim.hpp
	mkdir -p obj_dir/prof_loop
	$(VERILATOR) --cc --exe --build -O2 -Wno-fatal --prof-c -Mdir obj_dir/prof_loop \
	  --top-module ring_loop -GN=$(N) -CFLAGS "$(CXXFLAGS)" \
	  $(RTL_LOOP) $(TB_LOOP)

obj_dir/prof_flat/Vring_flat: $(RTL_FLAT) $(TB_FLAT) cpp/stim.hpp
	mkdir -p obj_dir/prof_flat
	$(VERILATOR) --cc --exe --build -O2 -Wno-fatal --prof-c -Mdir obj_dir/prof_flat \
	  --top-module ring_flat -GN=$(N) -CFLAGS "$(CXXFLAGS)" \
	  $(RTL_FLAT) $(TB_FLAT)

clean:
	rm -rf obj_dir gmon.out
