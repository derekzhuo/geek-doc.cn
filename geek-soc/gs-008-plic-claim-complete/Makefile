CROSS   ?= riscv64-elf-
CC      := $(CROSS)gcc
OBJDUMP := $(CROSS)objdump
OBJCOPY := $(CROSS)objcopy

CFLAGS  := -march=rv64imazicsr -mabi=lp64 -mcmodel=medany -mno-relax \
           -ffreestanding -nostdlib -nostartfiles -O2 -Wall -Wextra \
           -fno-stack-protector
LDFLAGS := -T firmware/link.ld -Wl,--build-id=none

OBJS := build/start.o build/uart.o build/plic.o build/main.o

all: build/firmware.bin build/firmware.dis build/firmware-cross.bin

build/start.o: firmware/start.S | build
	$(CC) $(CFLAGS) -c $< -o $@

HEADERS := firmware/uart.h firmware/plic.h

build/%.o: firmware/%.c $(HEADERS) | build
	$(CC) $(CFLAGS) -c $< -o $@

build/firmware.elf: $(OBJS)
	$(CC) $(CFLAGS) $(LDFLAGS) $^ -o $@

build/firmware.bin: build/firmware.elf
	$(OBJCOPY) -O binary $< $@

build/firmware.dis: build/firmware.elf
	$(OBJDUMP) -d $< > $@

# Same source with EXPECTED_RX=3 for the multi-character cross-check.
build/main-cross.o: firmware/main.c $(HEADERS) | build
	$(CC) $(CFLAGS) -DEXPECTED_RX=3 -c $< -o $@

build/firmware-cross.elf: build/start.o build/uart.o build/plic.o build/main-cross.o
	$(CC) $(CFLAGS) $(LDFLAGS) $^ -o $@

build/firmware-cross.bin: build/firmware-cross.elf
	$(OBJCOPY) -O binary $< $@

build:
	mkdir -p build

clean:
	rm -rf build

.PHONY: all clean
