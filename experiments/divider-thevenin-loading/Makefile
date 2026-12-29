NGSPICE ?= ngspice
PYTHON ?= python3

.PHONY: results clean

results: results/run.log results/compare.csv

results/run.log: divider-thevenin.cir
	@mkdir -p results
	$(NGSPICE) -b divider-thevenin.cir > results/run.log 2>&1

results/compare.csv: results/run.log analyze.py
	$(PYTHON) analyze.py

clean:
	rm -f results/run.log results/compare.csv
