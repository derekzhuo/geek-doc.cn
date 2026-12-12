VERILATOR ?= verilator
OBJ       := obj/sim
SIM       := $(OBJ)/tb_churn
SV        := $(abspath rtl/sink.sv) $(abspath tb/tb_top.sv)
CPP       := $(abspath cpp/tb_main.cpp)

.PHONY: all run clean
all: $(SIM)

$(SIM): $(SV) $(CPP) tb/tb_pkg.sv
	mkdir -p $(OBJ)
	$(VERILATOR) --cc --exe --build --build-jobs 4 --no-timing \
	  -Itb --top-module tb_top -Mdir $(OBJ) --o tb_churn $(SV) $(CPP)

run: $(SIM)
	$(SIM)

clean:
	rm -rf obj
