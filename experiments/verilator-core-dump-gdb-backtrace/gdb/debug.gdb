set pagination off
set confirm off
set print pretty on
set debuginfod enabled off
printf "\n=== SIGNAL AND BACKTRACE ===\n"
bt
printf "\n=== FRAME 0 DPI ===\n"
frame 0
info args
info locals
list
printf "\n=== FRAME 1 GENERATED MODEL ===\n"
frame 1
info args
info locals
list
printf "\n=== SHARED LIBRARIES ===\n"
info sharedlibrary
printf "\n=== EXECUTABLE AND CORE FILES ===\n"
info files
