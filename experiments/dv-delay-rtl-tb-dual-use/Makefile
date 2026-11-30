.PHONY: all check clean

all:
	bash -x ./scripts/run.sh

check:
	python3 scripts/check_results.py --results results --require-negative

clean:
	rm -rf build results
