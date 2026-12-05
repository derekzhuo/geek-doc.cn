VERILATOR ?= verilator
OBJ       := obj/sim
SIM       := $(OBJ)/dpi_batch
RTL       := $(abspath rtl/stream_delay.sv) $(abspath tb/tb_top.sv)
CPP       := $(abspath cpp/refmodel.cpp) $(abspath cpp/tb_main.cpp)

.PHONY: all run clean
all: $(SIM)

$(SIM): $(RTL) $(CPP)
	mkdir -p $(OBJ)
	$(VERILATOR) --cc --exe --build --build-jobs 4 --no-timing --top-module tb_top \
	  -Mdir $(OBJ) --o dpi_batch $(RTL) $(CPP)

run: $(SIM)
	$(SIM)

clean:
	rm -rf obj
