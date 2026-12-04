# LC006 分离调试信息实验：同一份 -O2 对象，三种发布形态对照
#   full     : -O2 -g，调试信息内嵌可执行文件（RelWithDebInfo 等价物）
#   split    : 链接后 objcopy 分离 .debug，主程序 strip 并加 .gnu_debuglink
#   stripped : strip --strip-all，不保留任何调试信息
#   nog      : -O2 -g0 参照组，用于量化调试信息本身的链接/体积代价
CXX ?= g++
OPT := -O2
WARN := -Wall -Wextra
SRC := src/main.cpp src/model.cpp src/core.cpp

.PHONY: all clean
all: build/full/sim build/split/sim build/stripped/sim build/nog/sim

# 带调试信息的对象（full/split/stripped 共用，保证唯一变量是发布形态）
build/obj-g/%.o: src/%.cpp src/sim_kernel.hpp
	@mkdir -p $(dir $@)
	$(CXX) $(OPT) $(WARN) -g -c $< -o $@

# 无调试信息对象（nog 参照组）
build/obj-ng/%.o: src/%.cpp src/sim_kernel.hpp
	@mkdir -p $(dir $@)
	$(CXX) $(OPT) $(WARN) -g0 -c $< -o $@

G_OBJS := $(patsubst src/%.cpp,build/obj-g/%.o,$(SRC))
NG_OBJS := $(patsubst src/%.cpp,build/obj-ng/%.o,$(SRC))

build/full/sim: $(G_OBJS)
	@mkdir -p $(dir $@)
	$(CXX) $(OPT) -g $(G_OBJS) -o $@

build/split/sim: $(G_OBJS)
	@mkdir -p $(dir $@)
	$(CXX) $(OPT) -g $(G_OBJS) -o $@
	objcopy --only-keep-debug $@ $@.debug
	objcopy --strip-debug $@
	objcopy --add-gnu-debuglink=$@.debug $@

build/stripped/sim: $(G_OBJS)
	@mkdir -p $(dir $@)
	$(CXX) $(OPT) -g $(G_OBJS) -o $@
	strip --strip-all $@

build/nog/sim: $(NG_OBJS)
	@mkdir -p $(dir $@)
	$(CXX) $(OPT) -g0 $(NG_OBJS) -o $@

clean:
	rm -rf build
