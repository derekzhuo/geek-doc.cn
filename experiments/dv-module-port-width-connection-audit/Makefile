.PHONY: run negative-control clean

run:
	@mkdir -p results
	@/bin/bash -o pipefail -c 'bash run.sh 2>&1 | tee results/run.log'

negative-control:
	@mkdir -p results
	@/bin/bash -o pipefail -c 'bash run.sh --negative-control 2>&1 | tee results/negative-control.log'

clean:
	@rm -rf results
