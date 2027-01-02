CROSS   ?= riscv64-elf-
CC      := $(CROSS)gcc
OBJDUMP := $(CROSS)objdump
OBJCOPY := $(CROSS)objcopy

CFLAGS  := -march=rv64imazicsr -mabi=lp64 -mcmodel=medany -mno-relax \
           -ffreestanding -nostdlib -nostartfiles -O2 -Wall -Wextra \
           -fno-stack-protector
LDFLAGS := -T firmware/link.ld -Wl,--build-id=none

BASE_OBJS := build/start.o build/uart.o build/plic.o
HEADERS   := firmware/uart.h firmware/plic.h

all: build/firmware.bin build/firmware-red.bin build/firmware-overflow.bin build/firmware.dis

build/start.o: firmware/start.S | build
	$(CC) $(CFLAGS) -c $< -o $@

build/%.o: firmware/%.c $(HEADERS) | build
	$(CC) $(CFLAGS) -c $< -o $@

# green firmware: 256-byte ring, live drain, EXPECT_RX=200
build/main-green.o: firmware/main.c $(HEADERS) | build
	$(CC) $(CFLAGS) -DEXPECT_RX=200 -c $< -o $@

build/firmware.elf: $(BASE_OBJS) build/main-green.o
	$(CC) $(CFLAGS) $(LDFLAGS) $^ -o $@

# red firmware: RX IRQ off, 16-byte polled buffer, no overflow stat, EXPECT_RX=64
build/main-red.o: firmware/main.c $(HEADERS) | build
	$(CC) $(CFLAGS) -DGS009_MODE_RED -DEXPECT_RX=64 -c $< -o $@

build/firmware-red.elf: $(BASE_OBJS) build/main-red.o
	$(CC) $(CFLAGS) $(LDFLAGS) $^ -o $@

# overflow firmware: 256-byte ring, main holds backlog until EXPECT_RX=384
build/main-overflow.o: firmware/main.c $(HEADERS) | build
	$(CC) $(CFLAGS) -DGS009_MODE_OVERFLOW -DEXPECT_RX=384 -c $< -o $@

build/firmware-overflow.elf: $(BASE_OBJS) build/main-overflow.o
	$(CC) $(CFLAGS) $(LDFLAGS) $^ -o $@

build/%.bin: build/%.elf
	$(OBJCOPY) -O binary $< $@

build/firmware.dis: build/firmware.elf
	$(OBJDUMP) -d $< > $@

build:
	mkdir -p build

clean:
	rm -rf build

.PHONY: all clean
