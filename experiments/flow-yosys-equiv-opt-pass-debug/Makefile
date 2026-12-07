IMAGE ?= geek-eda:0.4-flow
DOCKER := docker run --rm -v "$(PWD)":/work -w /work $(IMAGE)

.PHONY: run version pass fail cex clean

run: version pass cex

version:
	@$(DOCKER) yosys -V

pass:
	@$(DOCKER) bash run.sh

fail:
	@-$(DOCKER) yosys -s fail_wrong_map.ys

cex:
	@$(DOCKER) bash -lc 'iverilog -o cex_tb.vvp cex_tb.v && vvp cex_tb.vvp'

clean:
	@rm -f cex_tb.vvp
