VERILATOR ?= verilator
SEED      ?= 20261202
RTL       := rtl/sync_fifo.sv
TB        := tb/tb_top.sv
CPP       := cpp/scoreboard.cpp cpp/tb_main.cpp

.PHONY: all run run-bug clean

all: obj_dir/Vtb_top

obj_dir/Vtb_top: $(RTL) $(TB) $(CPP)
	$(VERILATOR) --cc --exe --build -j 4 --top-module tb_top \
	    --no-timing --Mdir obj_dir $(RTL) $(TB) $(CPP)

obj_dir_bug/Vtb_top: $(RTL) $(TB) $(CPP)
	$(VERILATOR) --cc --exe --build -j 4 --top-module tb_top \
	    --no-timing --Mdir obj_dir_bug +define+INJECT_BUG $(RTL) $(TB) $(CPP)

run: all
	./obj_dir/Vtb_top +SEED=$(SEED)

run-bug: obj_dir_bug/Vtb_top
	-./obj_dir_bug/Vtb_top +SEED=$(SEED)

clean:
	rm -rf obj_dir obj_dir_bug
