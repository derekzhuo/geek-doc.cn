CROSS      ?= arm-none-eabi-
CC         := $(CROSS)gcc
OBJDUMP    := $(CROSS)objdump

CPUFLAGS   := -mcpu=cortex-m3 -mthumb
WARNFLAGS  := -Wall -Wextra -Wshadow -Werror
CFLAGS     := $(CPUFLAGS) -g3 -O0 -ffreestanding -fno-builtin -std=c11 $(WARNFLAGS)
LDFLAGS    := $(CPUFLAGS) -nostdlib -Wl,--build-id=none

VARIANTS   := stack128-ram0 stack256-ram0 stack128-ram64
ELFS       := $(addprefix build/,$(addsuffix .elf,$(VARIANTS)))

.PHONY: all clean disasm
all: $(ELFS)

build/stack128-ram0.elf: DUMP_STACK_BYTES := 128
build/stack128-ram0.elf: DUMP_RAM_BYTES := 0
build/stack256-ram0.elf: DUMP_STACK_BYTES := 256
build/stack256-ram0.elf: DUMP_RAM_BYTES := 0
build/stack128-ram64.elf: DUMP_STACK_BYTES := 128
build/stack128-ram64.elf: DUMP_RAM_BYTES := 64

build/%.elf: src/main.c src/startup.S src/fault_entry.S link.ld
	@mkdir -p build
	$(CC) $(CFLAGS) -DDUMP_STACK_BYTES=$(DUMP_STACK_BYTES) \
		-DDUMP_RAM_BYTES=$(DUMP_RAM_BYTES) \
		src/main.c src/startup.S src/fault_entry.S \
		-T link.ld -Wl,-Map=build/$*.map $(LDFLAGS) -lgcc -o $@

disasm: all
	@mkdir -p results
	for v in $(VARIANTS); do \
		$(OBJDUMP) -d build/$$v.elf > results/disasm-$$v.txt; \
	done

clean:
	rm -rf build
	rm -f results/disasm-*.txt results/parse-*.json results/sizes.txt
