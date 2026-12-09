# 三种 coverage 形态各自独立 obj 目录，互不污染；除覆盖率开关外命令行完全一致
RTL := rtl/alu_lane.sv rtl/dut.sv
TB  := sim/tb.cpp
JOBS := $(shell nproc)

.PHONY: all build-base build-line build-full cov-off-demo clean

all: build-base build-line build-full

build-base: obj_base/Vdut

build-line: obj_line/Vdut

build-full: obj_full/Vdut

obj_base/Vdut: $(RTL) $(TB)
	verilator --cc $(RTL) --exe $(TB) --top-module dut \
		--Mdir obj_base --build -j $(JOBS)

obj_line/Vdut: $(RTL) $(TB)
	verilator --cc $(RTL) --exe $(TB) --top-module dut \
		--coverage-line \
		--Mdir obj_line --build -j $(JOBS)

obj_full/Vdut: $(RTL) $(TB)
	verilator --cc $(RTL) --exe $(TB) --top-module dut \
		--coverage-line --coverage-toggle \
		--Mdir obj_full --build -j $(JOBS)

# coverage_off 元注释对照：同一 RTL，一份保留注释、一份剥掉注释，均只开行覆盖。
# 元注释是源码级裁剪、需要重新 verilate，不存在运行时按模块采样的开关。
cov-off-demo:
	rm -rf work/covoff && mkdir -p work/covoff/on work/covoff/off
	cp rtl/cov_off_demo.v sim/tb_demo.cpp work/covoff/on/
	sed '/verilator coverage_off/d; /verilator coverage_on/d' \
		rtl/cov_off_demo.v > work/covoff/off/cov_off_demo.v
	cp sim/tb_demo.cpp work/covoff/off/
	(cd work/covoff/on && verilator --cc cov_off_demo.v --exe tb_demo.cpp \
		--top-module cov_off_demo --coverage-line --Mdir obj --build -j $(JOBS) \
		&& ./obj/Vcov_off_demo)
	(cd work/covoff/off && verilator --cc cov_off_demo.v --exe tb_demo.cpp \
		--top-module cov_off_demo --coverage-line --Mdir obj --build -j $(JOBS) \
		&& ./obj/Vcov_off_demo)

clean:
	rm -rf obj_base obj_line obj_full work
