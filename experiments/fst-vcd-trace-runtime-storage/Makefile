# LC015：同一 RTL/TB 的无波形、VCD、FST 三种构建
RTL      := $(abspath rtl/stream_core.sv)
TB       := $(abspath tb/tb_main.cpp)
OBJDIR   := obj
CLEAN    := $(OBJDIR) sim-notrace sim-vcd sim-fst waves *.vcd *.fst

.PHONY: all clean run
all: sim-notrace sim-vcd sim-fst

$(OBJDIR):
	mkdir -p $@

sim-notrace: $(RTL) $(TB) | $(OBJDIR)
	verilator --cc --exe --build -j 4 -Mdir $(OBJDIR)/notrace \
	  --top-module stream_core $(RTL) $(TB) -o $@
	cp $(OBJDIR)/notrace/$@ .

sim-vcd: $(RTL) $(TB) | $(OBJDIR)
	verilator --cc --exe --build -j 4 -Mdir $(OBJDIR)/vcd --trace \
	  --top-module stream_core -CFLAGS -DTRACE_VCD $(RTL) $(TB) -o $@
	cp $(OBJDIR)/vcd/$@ .

sim-fst: $(RTL) $(TB) | $(OBJDIR)
	verilator --cc --exe --build -j 4 -Mdir $(OBJDIR)/fst --trace-fst \
	  --top-module stream_core -CFLAGS -DTRACE_FST $(RTL) $(TB) -o $@
	cp $(OBJDIR)/fst/$@ .

run: all
	bash run.sh

clean:
	rm -rf $(CLEAN)
