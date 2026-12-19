PYTHON ?= python3

.PHONY: all test positive negative clean

all:
	PYTHON="$(PYTHON)" bash run.sh all

test: positive

positive:
	PYTHON="$(PYTHON)" bash run.sh positive

negative:
	PYTHON="$(PYTHON)" bash run.sh negative

clean:
	rm -rf sim_build __pycache__
