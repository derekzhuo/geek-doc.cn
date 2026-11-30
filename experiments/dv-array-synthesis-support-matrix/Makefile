.PHONY: all check clean

all:
	bash ./run.sh

check:
	node scripts/check-results.mjs results/tool.log "$(CURDIR)"
	node scripts/check-results.mjs results/tool.log "$(CURDIR)" --self-test

clean:
	rm -rf build results
