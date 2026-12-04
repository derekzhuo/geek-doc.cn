# 同一 RTL/TB 的线程扩展性构建：t1 为无 --threads 的顺序基线，
# t2/t4/t8/t12 分别以 --threads N 生成多线程 eval。
VERILATOR ?= verilator
RTL       := $(abspath rtl/multi_pipe.sv)
TB        := $(abspath tb/tb_main.cpp)
THREADS   := 2 4 8 12
BINS      := sim-t1 $(addprefix sim-t,$(THREADS))

.PHONY: all clean
all: $(BINS)

sim-t1:
	mkdir -p obj/t1
	$(VERILATOR) --cc --exe --build -j 4 -Mdir obj/t1 \
	  --top-module multi_pipe $(RTL) $(TB)
	cp obj/t1/Vmulti_pipe $@

sim-t%:
	mkdir -p obj/t$*
	$(VERILATOR) --cc --exe --build -j 4 --threads $* -Mdir obj/t$* \
	  --top-module multi_pipe $(RTL) $(TB)
	cp obj/t$*/Vmulti_pipe $@

clean:
	rm -rf obj $(BINS)
