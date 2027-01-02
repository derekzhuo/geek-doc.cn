PREFIX ?= riscv64-elf-
AS := $(PREFIX)as
LD := $(PREFIX)ld
OBJCOPY := $(PREFIX)objcopy
OBJDUMP := $(PREFIX)objdump
READELF := $(PREFIX)readelf

BUILD := build

.PHONY: firmware inspect clean

firmware: $(BUILD)/firmware.bin

$(BUILD):
	mkdir -p $@

$(BUILD)/probe.o: firmware/probe.S | $(BUILD)
	$(AS) -mno-relax -march=rv64imac_zicsr_zifencei -mabi=lp64 -o $@ $<

$(BUILD)/firmware.elf: $(BUILD)/probe.o firmware/link.ld
	$(LD) -nostdlib --no-relax -T firmware/link.ld -o $@ $(BUILD)/probe.o
	$(READELF) -h $@ | grep -E 'Entry point address|Machine|Class'

$(BUILD)/firmware.bin: $(BUILD)/firmware.elf
	$(OBJCOPY) -O binary $< $@

inspect: $(BUILD)/firmware.elf
	$(OBJDUMP) -d $< | head -80

clean:
	rm -rf $(BUILD)
