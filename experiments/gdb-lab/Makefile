CC ?= gcc
RISCV_CC ?= riscv64-unknown-elf-gcc
CFLAGS ?= -g -O0 -Wall -Wextra -fno-omit-frame-pointer
BUILD_DIR := build
NATIVE_BIN := $(BUILD_DIR)/session_target
INVOCATION_BIN := $(BUILD_DIR)/invocation_options
START_RUN_BIN := $(BUILD_DIR)/start_run_context
FIRST_LOOP_BIN := $(BUILD_DIR)/first-debug-loop/first_debug_loop
STEP_BOUNDARIES_BIN := $(BUILD_DIR)/step-boundaries/step_boundaries
CONTINUE_IGNORE_BIN := $(BUILD_DIR)/continue-ignore/continue_ignore
PRINT_FORMATS_BIN := $(BUILD_DIR)/print-formats/print_formats
EXAMINE_MEMORY_BIN := $(BUILD_DIR)/examine-memory/examine_memory
DISPLAY_PRINTF_BIN := $(BUILD_DIR)/display-printf/display_printf
INFO_REGISTERS_BIN := $(BUILD_DIR)/info-registers/registers_frame
INFO_LOCALS_ARGS_BIN := $(BUILD_DIR)/info-locals-args/locals_args
FRAME_UP_DOWN_BIN := $(BUILD_DIR)/frame-up-down/frame_stack
QUIT_DETACH_BIN := $(BUILD_DIR)/quit-detach/process_lifecycle
ATTACH_TARGET_BIN := $(BUILD_DIR)/gdb-attach/attach_target
BATCH_MODE_EX_BIN := $(BUILD_DIR)/batch-mode-ex/batch_probe
REMOTE_ELF := $(BUILD_DIR)/remote_target.elf
REMOTE_OBJ := $(BUILD_DIR)/remote_target.o
REMOTE_START_OBJ := $(BUILD_DIR)/remote_start.o

.PHONY: all native invocation start-run-context start-run-context-bin first-debug-loop first-debug-loop-bin step-boundaries step-boundaries-bin continue-ignore continue-ignore-bin print-formats print-formats-bin examine-memory examine-memory-bin display-printf display-printf-bin info-registers info-registers-bin info-locals-args info-locals-args-bin frame-up-down frame-up-down-bin quit-detach quit-detach-bin gdb-attach attach-target attach-target-bin batch-mode-ex batch-mode-ex-bin gdbinit debug-info-levels remote clean run

all: native remote

native: $(NATIVE_BIN)

invocation: $(INVOCATION_BIN)

start-run-context-bin: $(START_RUN_BIN)

start-run-context:
	CC="$(CC)" CFLAGS="$(CFLAGS)" bash scripts/run-start-run-context.sh

first-debug-loop:
	CC="$(CC)" bash scripts/run-first-debug-loop.sh

first-debug-loop-bin: $(FIRST_LOOP_BIN)

step-boundaries:
	CC="$(CC)" bash scripts/run-step-boundaries.sh

step-boundaries-bin: $(STEP_BOUNDARIES_BIN)

continue-ignore:
	CC="$(CC)" bash scripts/run-continue-ignore.sh

continue-ignore-bin: $(CONTINUE_IGNORE_BIN)

print-formats:
	CC="$(CC)" bash scripts/run-print-formats.sh

print-formats-bin: $(PRINT_FORMATS_BIN)

examine-memory:
	CC="$(CC)" bash scripts/run-examine-memory.sh

examine-memory-bin: $(EXAMINE_MEMORY_BIN)

display-printf:
	CC="$(CC)" bash scripts/run-display-printf.sh

display-printf-bin: $(DISPLAY_PRINTF_BIN)

info-registers:
	CC="$(CC)" bash scripts/run-info-registers.sh

info-registers-bin: $(INFO_REGISTERS_BIN)

info-locals-args:
	CC="$(CC)" bash scripts/run-info-locals-args.sh

info-locals-args-bin: $(INFO_LOCALS_ARGS_BIN)

frame-up-down:
	CC="$(CC)" bash scripts/run-frame-up-down.sh

frame-up-down-bin: $(FRAME_UP_DOWN_BIN)

quit-detach:
	CC="$(CC)" bash scripts/run-quit-detach.sh

quit-detach-bin: $(QUIT_DETACH_BIN)

attach-target gdb-attach:
	CC="$(CC)" CFLAGS="$(CFLAGS)" bash scripts/run-gdb-attach.sh

attach-target-bin: $(ATTACH_TARGET_BIN)

batch-mode-ex:
	CC="$(CC)" CFLAGS="$(CFLAGS)" bash scripts/run-gdb-batch-mode-ex.sh

batch-mode-ex-bin: $(BATCH_MODE_EX_BIN)

gdbinit: invocation

debug-info-levels:
	CC="$(CC)" bash scripts/run-debug-info-levels.sh

remote: $(REMOTE_ELF)

$(BUILD_DIR):
	mkdir -p $@

$(NATIVE_BIN): src/session_target.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) -o $@ $<

$(INVOCATION_BIN): src/invocation_options.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) -o $@ $<

$(START_RUN_BIN): src/start_run_context.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) -o $@ $<

$(FIRST_LOOP_BIN): src/first_debug_loop.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(STEP_BOUNDARIES_BIN): src/step_boundaries.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(CONTINUE_IGNORE_BIN): src/continue_ignore.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(PRINT_FORMATS_BIN): src/print_formats.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(EXAMINE_MEMORY_BIN): src/examine_memory.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(DISPLAY_PRINTF_BIN): src/display_printf.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(INFO_REGISTERS_BIN): src/registers_frame.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(INFO_LOCALS_ARGS_BIN): src/locals_args.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(FRAME_UP_DOWN_BIN): src/frame_stack.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(QUIT_DETACH_BIN): src/process_lifecycle.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(ATTACH_TARGET_BIN): src/attach_target.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(BATCH_MODE_EX_BIN): src/batch_probe.c | $(BUILD_DIR)
	mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -o $@ $<

$(REMOTE_OBJ): src/remote_target.c | $(BUILD_DIR)
	$(RISCV_CC) -march=rv64gc -mabi=lp64d -mcmodel=medany -g -O0 -Wall -Wextra \
		-ffreestanding -fno-builtin -c -o $@ $<

$(REMOTE_START_OBJ): src/remote_start.S | $(BUILD_DIR)
	$(RISCV_CC) -march=rv64gc -mabi=lp64d -mcmodel=medany -g -c -o $@ $<

$(REMOTE_ELF): $(REMOTE_OBJ) $(REMOTE_START_OBJ) linker/riscv64-virt.ld
	$(RISCV_CC) -march=rv64gc -mabi=lp64d -mcmodel=medany -nostdlib \
		-T linker/riscv64-virt.ld -o $@ $(REMOTE_OBJ) $(REMOTE_START_OBJ)

run: all
	bash scripts/run-session-targets.sh

clean:
	rm -rf $(BUILD_DIR)
