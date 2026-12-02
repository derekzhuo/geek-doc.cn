# --x-initial 0 / 1 / unique comparison, plus a reset-convergence control.
VERILATOR ?= verilator
BUILD := build
LOG := logs
# Verilator 5.054 accepts 0 / fast / unique (the legacy "1" setting is gone).
MODES := 0 fast unique
RTL := rtl/unreset_counter.sv
TB := tb/tb_xinit.sv
CPP := cpp/tb_main.cpp

.PHONY: all run reset clean
all: run reset

$(BUILD) $(LOG):
	mkdir -p $@

# Three modes on the unreset design, each built and run separately.
run: | $(BUILD) $(LOG)
	@set -e; for mode in $(MODES); do \
	  echo "== build --x-initial $$mode (USE_RESET=0)"; \
	  $(VERILATOR) --cc --exe --build -j 4 --no-timing -Wno-fatal \
	    --x-initial $$mode --top-module tb_xinit -GUSE_RESET=0 \
	    --Mdir $(BUILD)/x$$mode $(RTL) $(TB) $(CPP) \
	    > $(LOG)/build-x$$mode.log 2>&1; \
	  $(BUILD)/x$$mode/Vtb_xinit > $(LOG)/run-x$$mode.log 2>&1 || true; \
	done
	@echo "== unique build under runtime rand reset modes and seeds"
	$(BUILD)/xunique/Vtb_xinit +verilator+rand+reset+0 > $(LOG)/run-unique-rand0.log 2>&1 || true
	$(BUILD)/xunique/Vtb_xinit +verilator+rand+reset+1 > $(LOG)/run-unique-rand1.log 2>&1 || true
	$(BUILD)/xunique/Vtb_xinit +verilator+rand+reset+2 +verilator+seed+1 > $(LOG)/run-unique-rand2-seed1.log 2>&1 || true
	$(BUILD)/xunique/Vtb_xinit +verilator+rand+reset+2 +verilator+seed+2 > $(LOG)/run-unique-rand2-seed2.log 2>&1 || true
	$(BUILD)/xunique/Vtb_xinit +verilator+rand+reset+2 +verilator+seed+1 > $(LOG)/run-unique-rand2-seed1-rerun.log 2>&1 || true
	@cat $(LOG)/run-x0.log $(LOG)/run-xfast.log $(LOG)/run-xunique.log \
	     $(LOG)/run-unique-rand0.log $(LOG)/run-unique-rand1.log \
	     $(LOG)/run-unique-rand2-seed1.log $(LOG)/run-unique-rand2-seed2.log \
	     $(LOG)/run-unique-rand2-seed1-rerun.log

# Same three modes with an explicit reset: power-up differences must vanish.
reset: | $(BUILD) $(LOG)
	@set -e; for mode in $(MODES); do \
	  echo "== build --x-initial $$mode (USE_RESET=1)"; \
	  $(VERILATOR) --cc --exe --build -j 4 --no-timing -Wno-fatal \
	    --x-initial $$mode --top-module tb_xinit -GUSE_RESET=1 \
	    --Mdir $(BUILD)/r$$mode $(RTL) $(TB) $(CPP) \
	    > $(LOG)/build-r$$mode.log 2>&1; \
	  $(BUILD)/r$$mode/Vtb_xinit > $(LOG)/run-r$$mode.log 2>&1 || true; \
	done
	@cat $(LOG)/run-r0.log $(LOG)/run-rfast.log $(LOG)/run-runique.log

clean:
	rm -rf $(BUILD) $(LOG)
