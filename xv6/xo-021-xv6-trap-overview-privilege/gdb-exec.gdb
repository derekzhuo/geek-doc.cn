set pagination off
set confirm off
set architecture riscv:rv64
file kernel/kernel
target remote 127.0.0.1:1234

printf "\n=== CHECK 0: attach, CPU halted in kernel scheduler ===\n"
info registers pc sp tp satp sstatus stvec

# Catch the exec syscall (SYS_exec = 7) from the shell's child process.
break *0x3ffffff000 if $a7 == 7

printf "=== TRIGGER: feed ls + newline to the serial console ===\n"
shell sh -c 'printf "ls\n" > /tmp/xo021-serial.in'
continue

printf "\n=== CHECK 1: uservec entry for SYS_exec (a7 == 7), satp still user page table ===\n"
info registers pc sp tp a0 a1 a7 satp sstatus stvec sepc scause stval sscratch
x/4i $pc
printf "-- trapframe @TRAPFRAME before software save --\n"
x/36gx 0x3fffffe000

stepi
printf "\n=== CHECK 2: after csrw sscratch,a0, a0 saved into sscratch ===\n"
info registers pc a0 a1 a7 sscratch

while $pc != 0x3ffffff07e
  stepi
end
printf "\n=== CHECK 3: uservec after saving all registers, a0 rescued from sscratch ===\n"
info registers pc a0 sp t0 t1 sscratch
printf "-- trapframe @TRAPFRAME after software save --\n"
x/36gx 0x3fffffe000

while $pc != 0x8000259a
  stepi
end
printf "\n=== CHECK 4: usertrap entry, kernel page table active ===\n"
info registers pc sp a0 satp sstatus stvec sepc scause stval
set $p = cpus[0].proc
printf "pid=%d name=%s\n", $p->pid, $p->name
p/x $p->trapframe
p/x $p->kstack
p/x $p->pagetable
p/x $p->trapframe->epc
p/x $p->trapframe->a7
p/x $p->trapframe->a0
p/x $p->trapframe->a1

break prepare_return
continue
printf "\n=== CHECK 5: prepare_return entry after sys_exec ===\n"
info registers pc sp a0 satp sstatus stvec sepc scause stval
printf "pid=%d name=%s\n", $p->pid, $p->name
p/x $p->trapframe->epc
p/x $p->trapframe->a7
p/x $p->trapframe->a0
p/x $p->trapframe->a1
x/5gx $p->trapframe

break *0x3ffffff09c
continue
printf "\n=== CHECK 6: userret entry after prepare_return ===\n"
info registers pc sp a0 satp sstatus stvec sepc scause

disable 1
disable 3
while $pc != 0x3ffffff120
  stepi
end
printf "\n=== CHECK 7: at sret, registers restored from new exec trapframe ===\n"
info registers pc sp ra a0 a1 a7 sstatus sepc satp stvec
x/i $pc
tbreak *$sepc
continue
printf "\n=== CHECK 8: after sret, user pc follows exec entry ===\n"
info registers pc sp a0 a7 sstatus sepc satp stvec

detach
quit
