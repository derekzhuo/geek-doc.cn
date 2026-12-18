set pagination off
set confirm off
set architecture riscv:rv64
file /tmp/xv6-xo004/kernel/kernel
target remote 127.0.0.1:33441

define show_csr
  info registers pc sp tp mhartid mstatus sstatus mepc satp medeleg mideleg sie mie pmpaddr0 pmpcfg0 menvcfg mcounteren
end

break *0x80000000
continue
printf "\n=== CHECK 0: _entry before stack setup ===\n"
show_csr
x/8i $pc

break *0x80000054
continue
printf "\n=== CHECK 1: start entry, stack established by entry.S ===\n"
show_csr
p/x &stack0
p/x sizeof(stack0)

break *0x80000074
continue
printf "\n=== CHECK 2: after mstatus.MPP=S, before mepc write ===\n"
show_csr

break *0x80000080
continue
printf "\n=== CHECK 3: after mepc=main, before satp=0 ===\n"
show_csr

break *0x80000086
continue
printf "\n=== CHECK 4: after satp=0, before medeleg write ===\n"
show_csr

break *0x80000092
continue
printf "\n=== CHECK 5: after medeleg/mideleg writes, before sie update ===\n"
show_csr

break *0x8000009e
continue
printf "\n=== CHECK 6: after sie SEIE/STIE update, before PMP writes ===\n"
show_csr

break *0x800000ac
continue
printf "\n=== CHECK 7: after pmpaddr0/pmpcfg0, before menvcfg.ADUE ===\n"
show_csr

break *0x800000ba
continue
printf "\n=== CHECK 8: after menvcfg.ADUE, before timerinit ===\n"
show_csr

break *0x800000c6
continue
printf "\n=== CHECK 9: after timerinit and tp=hartid, immediately before mret ===\n"
show_csr
x/4i $pc

break *0x80000e2e
continue
printf "\n=== CHECK 10: after mret, stopped at main ===\n"
show_csr
x/6i $pc
bt 2
quit
