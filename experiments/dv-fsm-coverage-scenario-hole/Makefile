.PHONY: run baseline full clean

run:
	bash run.sh

baseline:
	.venv/bin/python run.py baseline
	-.venv/bin/python check_coverage.py results/baseline.json

full:
	.venv/bin/python run.py full
	.venv/bin/python check_coverage.py results/full.json

clean:
	rm -rf sim_build results __pycache__
