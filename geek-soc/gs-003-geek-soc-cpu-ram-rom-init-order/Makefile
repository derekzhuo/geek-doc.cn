PREFIX ?= riscv64-elf-
AS := $(PREFIX)as
LD := $(PREFIX)ld
OBJCOPY := $(PREFIX)objcopy
READELF := $(PREFIX)readelf

BUILD := build
START_OBJ := $(BUILD)/start.o
COMMON_LDFLAGS := -nostdlib --no-relax -T firmware/link.ld

.PHONY: firmware clean inspect

firmware: $(BUILD)/firmware.bin $(BUILD)/firmware-elf.elf

$(BUILD):
	mkdir -p $@

$(START_OBJ): firmware/start.S | $(BUILD)
	$(AS) -march=rv64gc -mabi=lp64d -o $@ $<

$(BUILD)/firmware.elf: $(START_OBJ) firmware/link.ld
	$(LD) $(COMMON_LDFLAGS) --defsym=firmware_start=0x80000000 -o $@ $(START_OBJ)

$(BUILD)/firmware.bin: $(BUILD)/firmware.elf
	$(OBJCOPY) -O binary $< $@
	$(READELF) -h $< | grep -E 'Entry point address|Machine|Class'

$(BUILD)/firmware-elf.elf: $(START_OBJ) firmware/link.ld
	$(LD) $(COMMON_LDFLAGS) --defsym=firmware_start=0x80000100 -o $@ $(START_OBJ)
	$(READELF) -h $@ | grep -E 'Entry point address|Machine|Class'

inspect: firmware
	$(PREFIX)objdump -d $(BUILD)/firmware.elf
	$(PREFIX)nm -n $(BUILD)/firmware.elf

clean:
	rm -rf $(BUILD)
