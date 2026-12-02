# Verilator signedness lint matrix — six configurations, real tool output.
VERILATOR ?= verilator
BUILD := build
LOG := logs

CONFIGS := 8u 8s 9u 9s
LINT_TOPS := signed_math lint_probes cast_probes

.PHONY: all lint run clean matrix
all: lint run

$(BUILD) $(LOG):
	mkdir -p $@

# Four declaration/config combinations across the two RTL probe files.
lint: | $(LOG)
	@set -e; for cfg in $(CONFIGS); do \
	  width=`echo $$cfg | sed 's/[us]//'`; \
	  sign=`echo $$cfg | sed 's/[0-9]//'`; \
	  if [ "$$sign" = "s" ]; then issigned=1; else issigned=0; fi; \
	  for top in $(LINT_TOPS); do \
	    log="$(LOG)/lint-$${cfg}-$${top}.log"; \
	    echo "== lint $$top WIDTH=$$width IS_SIGNED=$$issigned"; \
	    $(VERILATOR) --lint-only -Wall --top-module $$top \
	      -GWIDTH=$$width -GIS_SIGNED=$$issigned \
	      rtl/*.sv > $$log 2>&1 || true; \
	    sed -n '1,20p' $$log; \
	  done; \
	done
	@grep -h "%Warning" $(LOG)/*.log | sort | uniq -c | sort -rn > $(LOG)/warning-matrix.log || true
	@echo "---- warning matrix (count warning:file) ----"
	@cat $(LOG)/warning-matrix.log

# Runtime boundary vectors for the same four configurations.
run: | $(BUILD) $(LOG)
	@set -e; for cfg in $(CONFIGS); do \
	  width=`echo $$cfg | sed 's/[us]//'`; \
	  sign=`echo $$cfg | sed 's/[0-9]//'`; \
	  if [ "$$sign" = "s" ]; then issigned=1; else issigned=0; fi; \
	  $(VERILATOR) --cc --exe --build -j 4 --no-timing -Wno-fatal \
	    --top-module tb_signed -GWIDTH=$$width -GIS_SIGNED=$$issigned \
	    --Mdir $(BUILD)/$$cfg rtl/signed_math.sv tb/tb_signed.sv cpp/tb_main.cpp \
	    > $(LOG)/build-$${cfg}.log 2>&1; \
	  $(BUILD)/$$cfg/Vtb_signed > $(LOG)/run-$${cfg}.log 2>&1 || true; \
	done
	@cat $(LOG)/run-*.log

clean:
	rm -rf $(BUILD) $(LOG)
