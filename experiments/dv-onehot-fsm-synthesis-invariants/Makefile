.PHONY: all run clean

all: run

run:
	./run.sh

clean:
	rm -f results/*.log results/*.vcd results/*.v results/*.yw results/*.smtc
	rm -rf formal/good_bmc formal/good_prove
	rm -rf formal/witness_good_bmc formal/witness_good_prove
	rm -rf formal/witness_faulty_bmc formal/witness_faulty_prove
	rm -rf formal/witness_cover
