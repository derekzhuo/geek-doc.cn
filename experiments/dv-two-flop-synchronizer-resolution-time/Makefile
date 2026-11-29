.PHONY: run normal fault clean

run:
	sh run.sh

normal:
	iverilog -g2012 -Wall -s tb_sync_resolution -o normal.vvp sync_resolution_model.sv tb_sync_resolution.sv
	vvp normal.vvp

fault:
	iverilog -g2012 -Wall -DBYPASS_SECOND -s tb_sync_resolution -o fault.vvp sync_resolution_model.sv tb_sync_resolution.sv
	-vvp fault.vvp

clean:
	rm -f normal.vvp fault.vvp
