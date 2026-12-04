# 三组波形配置共用同一 RTL/TB，差异只在 verilate 选项：
#   full  默认深度全层次 dump
#   iface --trace-depth 1 只留顶层接口
#   state -DTSTATE_RESTRICT 打开 RTL 内 tracing_off 数据通路裁剪，保留 FSM/状态
VLINT = --top-module fault_alu -GINJECT_FAULT=1 --cc --exe --build --build-jobs 4
RTL := $(abspath rtl/fault_alu.sv)
TB  := $(abspath tb/tb_main.cpp)

all: sim-full sim-iface sim-state

sim-full:
	mkdir -p obj/full
	verilator $(VLINT) --trace -CFLAGS -DTRACE_VCD -Mdir obj/full --o $@ $(RTL) $(TB)
	cp obj/full/$@ $@

sim-iface:
	mkdir -p obj/iface
	verilator $(VLINT) --trace --trace-depth 1 -CFLAGS -DTRACE_VCD -Mdir obj/iface --o $@ $(RTL) $(TB)
	cp obj/iface/$@ $@

sim-state:
	mkdir -p obj/state
	verilator $(VLINT) --trace -DTSTATE_RESTRICT -CFLAGS -DTRACE_VCD -Mdir obj/state --o $@ $(RTL) $(TB)
	cp obj/state/$@ $@

clean:
	rm -rf obj sim-full sim-iface sim-state waves
