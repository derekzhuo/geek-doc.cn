IVERILOG ?= iverilog
VVP ?= vvp
PYTHON ?= python3
BUILD_DIR ?= build
RUN_LOG ?= $(BUILD_DIR)/run1.log

.PHONY: run clean

run:
	mkdir -p "$(BUILD_DIR)" "$(dir $(RUN_LOG))"
	@BUILD_DIR="$(abspath $(BUILD_DIR))" IVERILOG="$(IVERILOG)" VVP="$(VVP)" PYTHON="$(PYTHON)" ./run.sh > "$(RUN_LOG).tmp" 2>&1; status=$$?; tee "$(RUN_LOG)" < "$(RUN_LOG).tmp"; rm -f "$(RUN_LOG).tmp"; exit $$status

clean:
	rm -rf "$(BUILD_DIR)"
