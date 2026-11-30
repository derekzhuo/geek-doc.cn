SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c

.PHONY: run clean

run:
	./run.sh 2>&1 | tee results/run1.log

clean:
	rm -rf build results
