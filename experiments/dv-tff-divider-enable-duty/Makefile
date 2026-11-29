.PHONY: run normal fault clean

run:
	./run.sh

normal:
	mkdir -p build results
	iverilog -g2012 -Wall -s tb_tff_enable -o build/normal.vvp tff_enable.sv tb_tff_enable.sv
	for scenario in free fixed sparse; do \
		vvp build/normal.vvp +SCENARIO=$$scenario | tee results/normal_$$scenario.log || exit $$?; \
	done

fault:
	mkdir -p build results
	iverilog -g2012 -Wall -DBUG_IGNORE_ENABLE -s tb_tff_enable -o build/fault.vvp tff_enable.sv tb_tff_enable.sv
	@set +e; vvp build/fault.vvp +SCENARIO=sparse > results/fault.log 2>&1; rc=$$?; set -e; \
	while IFS= read -r line; do printf '%s\n' "$$line"; done < results/fault.log; \
	if test $$rc -ne 0 && grep -q 'TEST_FAIL' results/fault.log && grep -q 'verdict=FAIL' results/fault.log; then \
		printf 'FAULT_MUTATION_CAUGHT=yes raw_vvp_exit=%s\n' "$$rc"; \
	else \
		printf 'FAULT_MUTATION_CAUGHT=no raw_vvp_exit=%s\n' "$$rc"; exit 1; \
	fi

clean:
	rm -rf build
