# Reproduce all ngspice cases for the LDO regulation-loop teaching model.
# Requires ngspice (default /usr/local/bin/ngspice); self-contained LEVEL=1 model.
NGSPICE ?= /usr/local/bin/ngspice
CIRCUITS = ldo-load-step ldo-line-step ldo-ac-light ldo-ac-heavy

.PHONY: all results summary clean
all: results

results: $(addprefix results/,$(addsuffix .log,$(CIRCUITS))) results/run1.log results/metrics.csv

results/%.log: %.cir
	@mkdir -p results
	$(NGSPICE) -b $< > $@ 2>&1
	@if grep -qi '^Error' $@; then echo "FAIL: $<=="; grep -i '^Error' $@; exit 1; fi

results/run1.log results/metrics.csv: $(addprefix results/,$(addsuffix .log,$(CIRCUITS)))
	python3 analyze.py

summary: results/run1.log
	@cat results/run1.log

clean:
	rm -f results/*.log results/*.csv
