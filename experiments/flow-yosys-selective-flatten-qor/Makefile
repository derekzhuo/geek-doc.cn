IMAGE ?= geek-eda:0.4-flow

.PHONY: run clean

run:
	docker run --rm --user "$$(id -u):$$(id -g)" -e HOME=/tmp \
		-v "$$(pwd)":/work -w /work "$(IMAGE)" bash run.sh

clean:
	rm -f results/*.json results/*.v results/*.csv results/run1.log logs/*.log
