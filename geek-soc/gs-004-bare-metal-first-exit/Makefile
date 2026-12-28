PREFIX ?= riscv64-elf-
AS := $(PREFIX)as
LD := $(PREFIX)ld
OBJCOPY := $(PREFIX)objcopy
OBJDUMP := $(PREFIX)objdump
READELF := $(PREFIX)readelf

VMA_BASE ?= 0x80000000
LMA_BASE ?= 0x80000000
EXIT_CODE ?= 66
FINISH_STATUS ?= 0x5555
SETTLE_ITERS ?= 200000
FINISHER_WORD := $(shell printf '0x%08x' $$(($(EXIT_CODE) << 16 | $(FINISH_STATUS))))

BUILD := build
START_OBJ := $(BUILD)/start.o
LDFLAGS := -nostdlib --no-relax -T firmware/link.ld \
           --defsym=VMA_BASE=$(VMA_BASE) --defsym=LMA_BASE=$(LMA_BASE) \
           --defsym=EXIT_CODE=$(EXIT_CODE) --defsym=FINISH_STATUS=$(FINISH_STATUS) \
           --defsym=FINISHER_WORD=$(FINISHER_WORD)

.PHONY: firmware inspect clean

firmware: $(BUILD)/firmware.bin

$(BUILD):
	mkdir -p $@

$(START_OBJ): firmware/start.S | $(BUILD)
	$(AS) --defsym=EXIT_CODE=$(EXIT_CODE) --defsym=FINISH_STATUS=$(FINISH_STATUS) \
	      --defsym=FINISHER_WORD=$(FINISHER_WORD) --defsym=SETTLE_ITERS=$(SETTLE_ITERS) \
	      -march=rv64gc -mabi=lp64d -o $@ $<

$(BUILD)/firmware.elf: $(START_OBJ) firmware/link.ld
	$(LD) $(LDFLAGS) -o $@ $(START_OBJ)
	$(READELF) -h $@ | grep -E 'Entry point address|Machine|Class'
	$(READELF) -l $@ | grep -E 'LOAD|VMA|LMA|Mem|File'

$(BUILD)/firmware.bin: $(BUILD)/firmware.elf
	$(OBJCOPY) -O binary $< $@

inspect: $(BUILD)/firmware.elf
	$(OBJDUMP) -d $<
	$(READELF) -S $< | grep -E 'Name|\.text'

clean:
	rm -rf $(BUILD)
