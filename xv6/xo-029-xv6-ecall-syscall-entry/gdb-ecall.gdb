set pagination off
set confirm off
set architecture riscv:rv64
file kernel/kernel
target remote 127.0.0.1:1234

printf "\n=== CHECK 0: attach, CPU halted in kernel ===\n"
info registers pc sp satp sstatus stvec

break kexec

printf "=== TRIGGER: feed ecallprobe to serial ===\n"
shell sh -c 'printf "ecallprobe\n" > @SER@.in'
continue

printf "\n=== STAGE: at kernel kexec entry, arming user ecall breakpoints ===\n"
info registers pc a0
delete 1
break *@GETPID@
break *@WRITE@
break *@OPEN@
break *@CLOSE@
break *0x3ffffff000
break syscall
continue

printf "\n=== CHECK 1: at getpid stub ecall, before trap ===\n"
info registers pc a0 a1 a2 a3 a4 a5 a7 sepc scause sstatus satp
x/i $pc
continue
printf "\n=== CHECK 2: at uservec entry, hardware trap done ===\n"
info registers pc a0 a1 a2 a3 a4 a5 a7 sepc scause stval sstatus stvec satp
continue
printf "\n=== CHECK 3: at kernel syscall() entry ===\n"
set $p = cpus[0].proc
printf "pid=%d name=%s\n", $p->pid, $p->name
p/x $p->trapframe->epc
p/x $p->trapframe->a7
p/x $p->trapframe->a0
p/x $p->trapframe->a1
p/x $p->trapframe->a2
continue

printf "\n=== CHECK 4: at write stub ecall, before trap ===\n"
info registers pc a0 a1 a2 a3 a4 a5 a7 sepc scause sstatus satp
x/i $pc
x/s $a1
continue
printf "\n=== CHECK 5: at uservec entry, hardware trap done ===\n"
info registers pc a0 a1 a2 a3 a4 a5 a7 sepc scause stval sstatus stvec satp
continue
printf "\n=== CHECK 6: at kernel syscall() entry ===\n"
set $p = cpus[0].proc
printf "pid=%d name=%s\n", $p->pid, $p->name
p/x $p->trapframe->epc
p/x $p->trapframe->a7
p/x $p->trapframe->a0
p/x $p->trapframe->a1
p/x $p->trapframe->a2
continue

printf "\n=== CHECK 7: at open stub ecall, before trap ===\n"
info registers pc a0 a1 a2 a3 a4 a5 a7 sepc scause sstatus satp
x/i $pc
x/s $a0
continue
printf "\n=== CHECK 8: at uservec entry, hardware trap done ===\n"
info registers pc a0 a1 a2 a3 a4 a5 a7 sepc scause stval sstatus stvec satp
continue
printf "\n=== CHECK 9: at kernel syscall() entry ===\n"
set $p = cpus[0].proc
printf "pid=%d name=%s\n", $p->pid, $p->name
p/x $p->trapframe->epc
p/x $p->trapframe->a7
p/x $p->trapframe->a0
p/x $p->trapframe->a1
p/x $p->trapframe->a2
continue

printf "\n=== CHECK 10: at close stub ecall, before trap ===\n"
info registers pc a0 a1 a2 a3 a4 a5 a7 sepc scause sstatus satp
x/i $pc
continue
printf "\n=== CHECK 11: at uservec entry, hardware trap done ===\n"
info registers pc a0 a1 a2 a3 a4 a5 a7 sepc scause stval sstatus stvec satp
continue
printf "\n=== CHECK 12: at kernel syscall() entry ===\n"
set $p = cpus[0].proc
printf "pid=%d name=%s\n", $p->pid, $p->name
p/x $p->trapframe->epc
p/x $p->trapframe->a7
p/x $p->trapframe->a0
p/x $p->trapframe->a1
p/x $p->trapframe->a2
disable 2 3 4 5 6 7
detach
quit
