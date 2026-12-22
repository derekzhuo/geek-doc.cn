CROSS_COMPILE ?= arm-none-eabi-
CC := $(CROSS_COMPILE)gcc
SIZE := $(CROSS_COMPILE)size
OBJDUMP := $(CROSS_COMPILE)objdump

MODE ?= normal
WORDS ?= 256
BUILD_DIR := build/$(MODE)

CPU_FLAGS := -mcpu=cortex-m3 -mthumb
CFLAGS := $(CPU_FLAGS) -O0 -g3 -ffreestanding -fno-builtin -fno-stack-protector \
	-fno-tree-loop-distribute-patterns -fstack-usage -Wall -Wextra
LDFLAGS := -nostdlib -Wl,-T,src/linker.ld -Wl,-Map=$(BUILD_DIR)/firmware.map

.PHONY: all clean size disasm
all: $(BUILD_DIR)/firmware.elf

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(BUILD_DIR)/startup.o: src/startup.S src/linker.ld | $(BUILD_DIR)
	$(CC) $(CPU_FLAGS) -x assembler-with-cpp -c $< -o $@

$(BUILD_DIR)/main.o: src/main.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) -DPROBE_WORDS=$(WORDS) -DMODE_NAME='"$(MODE)"' -c $< -o $@

$(BUILD_DIR)/firmware.elf: $(BUILD_DIR)/startup.o $(BUILD_DIR)/main.o src/linker.ld
	$(CC) $(CFLAGS) $(LDFLAGS) $(BUILD_DIR)/startup.o $(BUILD_DIR)/main.o -o $@ -lgcc

size: $(BUILD_DIR)/firmware.elf
	$(SIZE) $<

disasm: $(BUILD_DIR)/firmware.elf
	$(OBJDUMP) -d $< > $(BUILD_DIR)/disassembly.txt

clean:
	rm -rf build
