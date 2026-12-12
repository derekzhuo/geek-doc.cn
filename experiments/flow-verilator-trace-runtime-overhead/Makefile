RTL    := $(abspath rtl/trace_runtime_core.sv)
TB     := $(abspath tb/tb_main.cpp)
OBJDIR := obj

.PHONY: all clean run
all: sim-notrace sim-vcd sim-fst

$(OBJDIR):
	mkdir -p $@

sim-notrace: $(RTL) $(TB) | $(OBJDIR)
	verilator --cc --exe --build -j 4 -Mdir $(OBJDIR)/notrace \
	  --top-module trace_runtime_core $(RTL) $(TB) -o $@
	cp $(OBJDIR)/notrace/$@ .

sim-vcd: $(RTL) $(TB) | $(OBJDIR)
	verilator --cc --exe --build -j 4 -Mdir $(OBJDIR)/vcd --trace \
	  --top-module trace_runtime_core -CFLAGS -DTRACE_VCD $(RTL) $(TB) -o $@
	cp $(OBJDIR)/vcd/$@ .

sim-fst: $(RTL) $(TB) | $(OBJDIR)
	verilator --cc --exe --build -j 4 -Mdir $(OBJDIR)/fst --trace-fst \
	  --top-module trace_runtime_core -CFLAGS -DTRACE_FST $(RTL) $(TB) -o $@
	cp $(OBJDIR)/fst/$@ .

run: all
	bash run.sh

clean:
	rm -rf $(OBJDIR) sim-notrace sim-vcd sim-fst waves/*.vcd waves/*.fst
