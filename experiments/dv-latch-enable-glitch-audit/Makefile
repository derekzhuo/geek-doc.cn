IVERILOG ?= iverilog
VVP ?= vvp
BUILD := build
RESULTS := results
COMMON := latch_enable_models.sv

.PHONY: all run fault clean

all: run fault

$(BUILD) $(RESULTS):
	mkdir -p $@

$(BUILD)/tb_sweep.vvp: $(COMMON) tb_latch_enable_sweep.sv | $(BUILD) $(RESULTS)
	$(IVERILOG) -g2012 -Wall -s tb_latch_enable_sweep -o $@ $^

$(BUILD)/tb_fault.vvp: $(COMMON) tb_filter_bypass_fault.sv | $(BUILD) $(RESULTS)
	$(IVERILOG) -g2012 -Wall -s tb_filter_bypass_fault -o $@ $^

run: $(BUILD)/tb_sweep.vvp
	@$(VVP) $<; status=$$?; echo "make_run_exit=$$status"; exit $$status

fault: $(BUILD)/tb_fault.vvp
	@set +e; $(VVP) $< > $(RESULTS)/fault.log 2>&1; status=$$?; \
	cat $(RESULTS)/fault.log; echo "fault_vvp_exit=$$status" | tee -a $(RESULTS)/fault.log; \
	if [ $$status -eq 1 ]; then echo "make_fault_exit=0 (expected raw exit 1)" | tee -a $(RESULTS)/fault.log; exit 0; \
	else echo "make_fault_exit=1 (raw exit was not 1)" | tee -a $(RESULTS)/fault.log; exit 1; fi

clean:
	rm -rf $(BUILD)
