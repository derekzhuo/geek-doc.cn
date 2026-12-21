.PHONY: run evidence clean

run:
	bash run.sh

evidence:
	mkdir -p results
	printf 'bash run.sh\n' > results/run1.log
	bash run.sh >> results/run1.log 2>&1

clean:
	rm -rf .build build
