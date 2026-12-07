IMAGE ?= geek-eda:0.4-flow
DOCKER := docker run --rm -v "$(PWD)":/work -w /work $(IMAGE)

.PHONY: run green fail clean

run: green fail

green:
	@$(DOCKER) bash run-green.sh

fail:
	@$(DOCKER) bash run-fail.sh

clean:
	@rm -f *.log
