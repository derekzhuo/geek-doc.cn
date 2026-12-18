set pagination off
set confirm off
set architecture riscv:rv64
file /tmp/xv6-xo004/kernel/kernel
target remote 127.0.0.1:33442
break start
continue
printf "\n=== HART STOP 1: start entry ===\n"
info threads
info registers pc sp tp mhartid a0 a1
p/x &stack0
continue
printf "\n=== HART STOP 2: next start entry ===\n"
info threads
info registers pc sp tp mhartid a0 a1
p/x &stack0
quit
