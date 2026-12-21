PYTHON ?= python3

.PHONY: results plots all

results:
	$(PYTHON) run_experiments.py

plots:
	$(PYTHON) plot_results.py --results-dir results --output-dir figures

all: results plots
