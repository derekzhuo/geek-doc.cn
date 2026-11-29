#!/usr/bin/env bash
set -u -o pipefail
cd "$(dirname "$0")"
mkdir -p build results

version="$(iverilog -V 2>&1)"
printf '$ iverilog -V\n%s\n' "${version%%$'\n'*}"

printf '%s\n' '$ iverilog -g2012 -Wall -s tb -o build/simv handshake_counter.v tb_window.v'
iverilog -g2012 -Wall -s tb -o build/simv handshake_counter.v tb_window.v
compile_rc=$?
printf 'RC compile=%d\n' "$compile_rc"
if [ "$compile_rc" -ne 0 ]; then
    exit "$compile_rc"
fi

printf '%s\n' '$ vvp build/simv'
vvp build/simv 2>&1 | tee results/sim.log
vvp_rc=${PIPESTATUS[0]}
printf 'RC vvp=%d\n' "$vvp_rc"
if [ "$vvp_rc" -ne 0 ]; then
    exit "$vvp_rc"
fi
cp build/window.vcd results/window.vcd

printf '%s\n' '$ python3 parse_vcd.py build/window.vcd results/sim.log'
python3 parse_vcd.py build/window.vcd results/sim.log | tee results/parse.log
parse_rc=${PIPESTATUS[0]}
printf 'RC parse=%d\n' "$parse_rc"

printf '%s\n' '$ wc -c build/window.vcd'
wc -c build/window.vcd
printf 'RC overall=%d\n' "$parse_rc"
exit "$parse_rc"
