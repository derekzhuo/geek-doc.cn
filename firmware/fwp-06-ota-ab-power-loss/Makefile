CROSS ?= arm-none-eabi-
CC := $(CROSS)gcc
OBJDUMP := $(CROSS)objdump
SIZE := $(CROSS)size

CFLAGS := -mcpu=cortex-m3 -mthumb -ffreestanding -fno-builtin -nostdlib \
	-Os -g -Wall -Wextra -Werror -std=c17 -Isrc
LDFLAGS := -T linker.ld -Wl,-Map=build/ota-boot.map,--gc-sections

SRCS := src/main.c src/startup.S src/semihost.S
ELF := build/ota-boot.elf

.PHONY: all clean disasm

all: $(ELF)

$(ELF): $(SRCS) linker.ld
	@mkdir -p build
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $(SRCS) -lgcc
	$(SIZE) $@

disasm: $(ELF)
	$(OBJDUMP) -d $(ELF) > build/ota-boot.disasm.txt

clean:
	rm -rf build
