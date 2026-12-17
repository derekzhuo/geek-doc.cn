IVERILOG ?= iverilog
VVP ?= vvp

RTL := rtl/axi4_teaching_master.v rtl/axi4_teaching_slave.v
POS_TB := tb/tb_axi4_channels.v
NEG_TB := tb/tb_valid_drop_negative.v
POS_OUT := build/axi4_channels.out
NEG_OUT := build/valid_drop_negative.out

.PHONY: all run positive negative clean

all: run

build:
	mkdir -p build

$(POS_OUT): $(RTL) $(POS_TB) | build
	$(IVERILOG) -g2012 -Wall -o $@ $(POS_TB) $(RTL)

$(NEG_OUT): $(NEG_TB) | build
	$(IVERILOG) -g2012 -Wall -o $@ $(NEG_TB)

positive: $(POS_OUT)
	$(VVP) $(POS_OUT)

negative: $(NEG_OUT)
	$(VVP) $(NEG_OUT)

run: positive negative

clean:
	rm -rf build
