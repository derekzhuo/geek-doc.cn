PYTHON ?= python3

.PHONY: results plots clean

results:
	$(PYTHON) run_experiments.py --out results

plots:
	$(PYTHON) make_site_charts.py --out figures

clean:
	rm -rf results figures
