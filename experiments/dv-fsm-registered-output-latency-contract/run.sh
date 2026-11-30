#!/bin/sh
set -eu

BUILD_DIR=${BUILD_DIR:-build}
RUN_LOG=${RUN_LOG:-build/run1.log}
IVERILOG=${IVERILOG:-iverilog}
VVP=${VVP:-vvp}
PYTHON=${PYTHON:-python3}
SOURCES="fsm_output_contract.sv tb_output_contract.sv"

mkdir -p "$BUILD_DIR"
printf 'DATE=%s\n' "$(date +%F)"
printf 'SYSTEM=%s\n' "$(uname -srm)"
printf 'TOOL='
"$IVERILOG" -V 2>/dev/null | awk 'NR == 1 { print; exit }'
printf 'COMMAND=%s -g2012 -Wall -s tb_output_contract -o %s/normal.vvp %s\n' \
    "$IVERILOG" "$BUILD_DIR" "$SOURCES"
"$IVERILOG" -g2012 -Wall -s tb_output_contract -o "$BUILD_DIR/normal.vvp" $SOURCES
printf 'COMMAND=%s %s/normal.vvp +EVENTS=%s/normal_events.csv\n' "$VVP" "$BUILD_DIR" "$BUILD_DIR"
"$VVP" "$BUILD_DIR/normal.vvp" "+EVENTS=$BUILD_DIR/normal_events.csv"
printf 'COMMAND=%s check_events.py --events %s/normal_events.csv\n' "$PYTHON" "$BUILD_DIR"
"$PYTHON" check_events.py --events "$BUILD_DIR/normal_events.csv"

printf 'COMMAND=%s -g2012 -Wall -DBUG_BYPASS_REGISTER -s tb_output_contract -o %s/fault.vvp %s\n' \
    "$IVERILOG" "$BUILD_DIR" "$SOURCES"
"$IVERILOG" -g2012 -Wall -DBUG_BYPASS_REGISTER -s tb_output_contract -o "$BUILD_DIR/fault.vvp" $SOURCES
"$VVP" "$BUILD_DIR/fault.vvp" "+EVENTS=$BUILD_DIR/fault_events.csv"

set +e
"$PYTHON" check_events.py --events "$BUILD_DIR/fault_events.csv" > "$BUILD_DIR/fault_check.log" 2>&1
fault_status=$?
set -e
cat "$BUILD_DIR/fault_check.log"
printf 'RAW_FAULT_CHECK_EXIT=%s\n' "$fault_status"

if [ "$fault_status" -ne 1 ]; then
    printf 'EXPECTED_FAULT_CONFIRMATION_FAIL reason=unexpected_exit\n'
    exit 1
fi

grep -F 'CHECK impl=registered index=1 field=time_ns actual=25 expected=35 verdict=FAIL' \
    "$BUILD_DIR/fault_check.log" >/dev/null
grep -F 'SUMMARY status=FAIL checks=76 errors=28 comb_events=10 registered_events=10 comb_off_edge=4 registered_off_edge=4' \
    "$BUILD_DIR/fault_check.log" >/dev/null
printf 'EXPECTED_FAULT_CONFIRMED raw_exit=%s checks=76 errors=28 first_error=registered_event_1_time\n' "$fault_status"
printf 'RUN_PASS normal_checks=64 fault_exit=%s\n' "$fault_status"
