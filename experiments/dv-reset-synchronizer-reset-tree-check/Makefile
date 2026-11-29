SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c

.PHONY: run clean

run:
	@mkdir -p results
	@./run.sh 2>&1 | tee results/run.log
	@diff -u expected/run.log results/run.log

clean:
	rm -rf build results
