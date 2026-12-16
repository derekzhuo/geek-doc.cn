set pagination off
set confirm off
set debuginfod enabled off
printf "\n=== STRIPPED BINARY BACKTRACE ===\n"
bt
printf "\n=== STRIPPED FRAME 0 ===\n"
frame 0
info args
info locals
info source
