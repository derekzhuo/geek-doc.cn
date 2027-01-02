CROSS   ?= riscv64-elf-
CC      := $(CROSS)gcc
OBJDUMP := $(CROSS)objdump
OBJCOPY := $(CROSS)objcopy

CFLAGS  := -march=rv64imazicsr -mabi=lp64 -mcmodel=medany -mno-relax \
           -ffreestanding -nostdlib -nostartfiles -O2 -Wall -Wextra \
           -fno-stack-protector
LDFLAGS := -T firmware/link.ld -Wl,--build-id=none

OBJS := build/start.o build/uart.o build/clint.o build/main.o

all: build/firmware.bin build/firmware.dis

build/start.o: firmware/start.S | build
	$(CC) $(CFLAGS) -c $< -o $@

build/%.o: firmware/%.c | build
	$(CC) $(CFLAGS) -c $< -o $@

build/firmware.elf: $(OBJS)
	$(CC) $(CFLAGS) $(LDFLAGS) $^ -o $@

build/firmware.bin: build/firmware.elf
	$(OBJCOPY) -O binary $< $@

build/firmware.dis: build/firmware.elf
	$(OBJDUMP) -d $< > $@

build:
	mkdir -p build

clean:
	rm -rf build

.PHONY: all clean
