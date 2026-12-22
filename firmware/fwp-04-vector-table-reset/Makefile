CROSS_COMPILE ?= arm-none-eabi-
CC := $(CROSS_COMPILE)gcc
OBJDUMP := $(CROSS_COMPILE)objdump
SIZE := $(CROSS_COMPILE)size

VARIANT ?= correct
DEFINES ?=
BUILD_DIR := build/$(VARIANT)

CPU_FLAGS := -mcpu=cortex-m3 -mthumb
CFLAGS := $(CPU_FLAGS) -O0 -g3 -ffreestanding -fno-builtin \
	-fno-stack-protector -fno-tree-loop-distribute-patterns \
	-Wall -Wextra $(DEFINES) -DVARIANT_NAME='"$(VARIANT)"'
LDFLAGS := -nostdlib -Wl,-T,src/linker.ld -Wl,-Map=$(BUILD_DIR)/firmware.map

.PHONY: all clean disasm size
all: $(BUILD_DIR)/firmware.elf

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(BUILD_DIR)/startup.o: src/startup.S src/linker.ld | $(BUILD_DIR)
	$(CC) $(CPU_FLAGS) $(DEFINES) -x assembler-with-cpp -c $< -o $@

$(BUILD_DIR)/main.o: src/main.c src/uart.h | $(BUILD_DIR)
	$(CC) $(CFLAGS) -c src/main.c -o $@

$(BUILD_DIR)/uart.o: src/uart.c src/uart.h | $(BUILD_DIR)
	$(CC) $(CFLAGS) -c src/uart.c -o $@

$(BUILD_DIR)/firmware.elf: $(BUILD_DIR)/startup.o $(BUILD_DIR)/main.o $(BUILD_DIR)/uart.o src/linker.ld
	$(CC) $(CFLAGS) $(LDFLAGS) $(BUILD_DIR)/startup.o $(BUILD_DIR)/main.o $(BUILD_DIR)/uart.o -o $@

disasm: $(BUILD_DIR)/firmware.elf
	$(OBJDUMP) -d $(BUILD_DIR)/firmware.elf > $(BUILD_DIR)/disassembly.txt
	$(OBJDUMP) -s -j .vectors $(BUILD_DIR)/firmware.elf > $(BUILD_DIR)/vectors-hexdump.txt
	$(OBJDUMP) -h $(BUILD_DIR)/firmware.elf > $(BUILD_DIR)/section-headers.txt
	$(SIZE) $(BUILD_DIR)/firmware.elf > $(BUILD_DIR)/size.txt

size: $(BUILD_DIR)/firmware.elf
	$(SIZE) $(BUILD_DIR)/firmware.elf

clean:
	rm -rf build
