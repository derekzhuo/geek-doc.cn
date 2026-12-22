CROSS      ?= arm-none-eabi-
CC         := $(CROSS)gcc
OBJDUMP    := $(CROSS)objdump
ADDR2LINE  := $(CROSS)addr2line

CPUFLAGS   := -mcpu=cortex-m3 -mthumb
WARNFLAGS  := -Wall -Wextra -Wshadow
CFLAGS     := $(CPUFLAGS) -g3 -O0 -ffreestanding -fno-builtin -std=c11 $(WARNFLAGS)
LDFLAGS    := $(CPUFLAGS) -nostdlib -Wl,--build-id=none

VARIANTS   := udf-forced usage-psp mpu-handler
ELFS       := $(addprefix build/,$(addsuffix .elf,$(VARIANTS)))

.PHONY: all clean disasm
all: $(ELFS)

build/udf-forced.elf: src/main.c src/startup.S src/fault_entry.S link.ld
	$(CC) $(CFLAGS) -DSCENARIO=1 -DUSE_PSP=0 \
		-DENABLE_BUSFAULT=0 -DENABLE_USAGEFAULT=0 -DENABLE_MEMFAULT=0 \
		src/main.c src/startup.S src/fault_entry.S \
		-T link.ld -Wl,-Map=build/udf-forced.map $(LDFLAGS) -lgcc -o $@

build/usage-psp.elf: src/main.c src/startup.S src/fault_entry.S link.ld
	$(CC) $(CFLAGS) -DSCENARIO=1 -DUSE_PSP=1 \
		-DENABLE_BUSFAULT=0 -DENABLE_USAGEFAULT=1 -DENABLE_MEMFAULT=0 \
		src/main.c src/startup.S src/fault_entry.S \
		-T link.ld -Wl,-Map=build/usage-psp.map $(LDFLAGS) -lgcc -o $@

build/mpu-handler.elf: src/main.c src/startup.S src/fault_entry.S link.ld
	$(CC) $(CFLAGS) -DSCENARIO=2 -DUSE_PSP=0 -DFAULT_ADDR=0x20008000 \
		-DENABLE_BUSFAULT=0 -DENABLE_USAGEFAULT=0 -DENABLE_MEMFAULT=1 \
		src/main.c src/startup.S src/fault_entry.S \
		-T link.ld -Wl,-Map=build/mpu-handler.map $(LDFLAGS) -lgcc -o $@

disasm: all
	mkdir -p results
	for v in $(VARIANTS); do \
		$(OBJDUMP) -d -S build/$$v.elf > results/disasm-$$v.txt; \
	done

clean:
	rm -f build/*.elf build/*.map build/qemu-*.log results/disasm-*.txt
