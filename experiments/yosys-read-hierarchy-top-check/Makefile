.PHONY: run docker clean

run:
	bash run.sh

docker:
	docker run --rm -v "$(CURDIR):/work" -w /work geek-eda:0.5-asic bash run.sh

clean:
	rm -f results/*.log
