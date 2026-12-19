IMAGE ?= geek-eda:xv6
PLATFORM ?= linux/amd64

.PHONY: run clean

run:
	docker run --rm --platform $(PLATFORM) \
		-v "$(CURDIR)":/work -w /work $(IMAGE) bash run.sh

clean:
	rm -rf build/*
