.PHONY: run negative-control evidence clean

run:
	@mkdir -p results
	@/bin/bash -o pipefail -c 'bash run.sh 2>&1 | tee results/run.log'

negative-control:
	@mkdir -p results
	@/bin/bash -o pipefail -c 'bash run.sh --negative-control 2>&1 | tee results/negative-control.log'

evidence:
	@mkdir -p results
	@/bin/bash -o pipefail -c '\
		set +e; \
		bash run.sh --negative-control 2>&1 | tee results/negative-control.log; \
		negative_rc=$${PIPESTATUS[0]}; \
		printf "negative_control_exit=%d\n" "$$negative_rc"; \
		bash run.sh 2>&1 | tee results/run.log; \
		recovered_rc=$${PIPESTATUS[0]}; \
		printf "recovered_full_audit_exit=%d\n" "$$recovered_rc"; \
		[[ "$$negative_rc" -eq 1 && "$$recovered_rc" -eq 0 ]]; \
	'

clean:
	@rm -rf results
