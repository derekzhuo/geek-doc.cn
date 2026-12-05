VERILATOR ?= verilator
SEED      ?= 1
OBJ       := obj/seed-$(SEED)
SIM       := $(OBJ)/seed_demo
RTL       := $(abspath rtl/poly_acc.sv) $(abspath tb/tb_top.sv)
CPP       := $(abspath cpp/tb_main.cpp)

.PHONY: build clean

build: $(SIM)

$(SIM): $(RTL) $(CPP)
	mkdir -p $(OBJ)
	$(VERILATOR) --cc --exe --build --build-jobs 4 --no-timing \
	  --top-module tb_top -GSEED=$(SEED) \
	  -Mdir $(OBJ) --o seed_demo $(RTL) $(CPP)

clean:
	rm -rf obj
