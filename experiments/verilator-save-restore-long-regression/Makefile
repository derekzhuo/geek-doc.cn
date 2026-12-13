VERILATOR ?= verilator
ROOT      := $(abspath .)
CXXFLAGS  := -std=c++17 -O2 -I$(ROOT)/cpp
RTL       := $(ROOT)/rtl/acc_model.sv
DPI       := $(ROOT)/cpp/dpi_io.cpp

.PHONY: all clean

all: obj_dir/cold/Vacc_model obj_dir/save/Vacc_model obj_dir/restore/Vacc_model

obj_dir/cold/Vacc_model: $(RTL) $(DPI) $(ROOT)/cpp/tb_cold.cpp cpp/harness.hpp
	mkdir -p obj_dir/cold
	$(VERILATOR) --cc --exe --build --savable -O2 -Wno-fatal -Mdir obj_dir/cold \
	  --top-module acc_model -CFLAGS "$(CXXFLAGS)" $(RTL) $(DPI) $(ROOT)/cpp/tb_cold.cpp

obj_dir/save/Vacc_model: $(RTL) $(DPI) $(ROOT)/cpp/tb_save.cpp cpp/harness.hpp
	mkdir -p obj_dir/save
	$(VERILATOR) --cc --exe --build --savable -O2 -Wno-fatal -Mdir obj_dir/save \
	  --top-module acc_model -CFLAGS "$(CXXFLAGS)" $(RTL) $(DPI) $(ROOT)/cpp/tb_save.cpp

obj_dir/restore/Vacc_model: $(RTL) $(DPI) $(ROOT)/cpp/tb_restore.cpp cpp/harness.hpp
	mkdir -p obj_dir/restore
	$(VERILATOR) --cc --exe --build --savable -O2 -Wno-fatal -Mdir obj_dir/restore \
	  --top-module acc_model -CFLAGS "$(CXXFLAGS)" $(RTL) $(DPI) $(ROOT)/cpp/tb_restore.cpp

clean:
	rm -rf obj_dir results/snapshot.vmss dpi_records.bin
