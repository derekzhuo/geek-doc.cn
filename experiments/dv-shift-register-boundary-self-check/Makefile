IVERILOG ?= iverilog
VVP ?= vvp
TOP := tb_shift_register
SRC := shift_register.sv tb_shift_register.sv
BUILD := build

.PHONY: run clean

run:
	bash run.sh

$(BUILD)/normal.vvp: $(SRC)
	mkdir -p $(BUILD)
	$(IVERILOG) -g2012 -Wall -s $(TOP) -o $@ $(SRC)

$(BUILD)/fault.vvp: $(SRC)
	mkdir -p $(BUILD)
	$(IVERILOG) -g2012 -Wall -DBUG_SWAP_FIRST_TWO -s $(TOP) -o $@ $(SRC)

clean:
	rm -rf $(BUILD)
