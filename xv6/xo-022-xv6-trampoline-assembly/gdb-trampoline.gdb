set pagination off
set confirm off
set architecture riscv:rv64
file kernel/kernel
target remote 127.0.0.1:1234

printf "\n=== CHECK 0: attach, halted in kernel ===\n"
info threads
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch
bt 3
p/x (long)&trampoline
p/x (long)&uservec
p/x (long)&userret
p/x (long)&kernelvec
p/x (long)&usertrap
p/x (long)&prepare_return
p/x (long)&stack0
p/x (long)&uservec - (long)&trampoline
p/x (long)&userret - (long)&trampoline
p/x cpus[0].proc
disassemble 0x80006000,0x80006124

break kernelvec
continue
printf "\n=== CHECK 1: kernel-mode trap enters kernelvec, not trampoline ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch
x/i $pc
x/i $sepc
bt 4
delete 1

set $tr = 0x3ffffff000
break *($tr + ((long)&uservec - (long)&trampoline))
break *($tr + ((long)&userret - (long)&trampoline))
break usertrap
break prepare_return
info breakpoints
shell printf "ls\n" > @SER@.in
continue
printf "\n=== CHECK 2: prepare_return entry, first pass after console wakeup ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch a0 a1 a7
bt 4
set $p = (struct proc *)cpus[0].proc
printf "pid=%d name=%s\n", $p->pid, $p->name
p/x $p->trapframe
p/x $p->kstack
p/x $p->trapframe->epc
continue
printf "\n=== CHECK 3: userret entry, a0 carries user satp ===\n"
info registers pc tp satp stvec sstatus sepc scause stval sscratch a0
p/x (unsigned long)$sp
p/x $p->trapframe->kernel_satp
p/x $p->trapframe->kernel_sp
p/x $p->trapframe->kernel_trap
p/x $p->trapframe->kernel_hartid
p/x $p->trapframe->epc
p/x $p->trapframe->a0
set $user_epc = (unsigned long)$p->trapframe->epc
printf "\n=== CHECK 4: stepi through userret ===\n"
set $i = 0
while $i < 45
  stepi
  set $i = $i + 1
  printf "RET %02d pc=%#lx a0=%#lx sp=%#lx satp=%#lx sstatus=%#lx\n", $i, $pc, $a0, $sp, $satp, $sstatus
  if (unsigned long)$pc == 0x3ffffff120
    loop_break
  end
end
printf "RET_STEPS=%d SRET_PC=%#lx\n", $i, $pc
printf "\n=== CHECK 4B: execute sret, land on user epc ===\n"
printf "user_epc=%#lx\n", $user_epc
tbreak *$user_epc
continue
printf "AFTER_SRET pc=%#lx sp=%#lx tp=%#lx satp=%#lx stvec=%#lx sstatus=%#lx sepc=%#lx a0=%#lx a1=%#lx a7=%#lx\n", $pc, $sp, $tp, $satp, $stvec, $sstatus, $sepc, $a0, $a1, $a7
continue
printf "\n=== CHECK 5: uservec entry, ecall read from sh ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch a0 a1 a2 a7
x/i $pc
printf "\n=== CHECK 6: stepi through uservec ===\n"
set $j = 0
while $j < 55
  stepi
  set $j = $j + 1
  printf "VEC %02d pc=%#lx a0=%#lx t0=%#lx sp=%#lx tp=%#lx sscratch=%#lx satp=%#lx\n", $j, $pc, $a0, $t0, $sp, $tp, $sscratch, $satp
  if (unsigned long)$pc == (unsigned long)&usertrap
    loop_break
  end
end
printf "VEC_STEPS=%d ENTER_USERTRAP_PC=%#lx\n", $j, $pc
printf "\n=== CHECK 7: usertrap entry, kernel stack and kernel page table active ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch a0 a1 a7
bt 3
p/x $p->trapframe->epc
p/x $p->trapframe->a0
p/x $p->trapframe->a1
p/x $p->trapframe->a2
p/x $p->trapframe->a7
p/x $p->trapframe->sp
p/x $p->trapframe->tp
continue
printf "\n=== CHECK 8: prepare_return entry, stvec points back at kernelvec ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch a0 a1 a7
bt 3
delete
detach
quit
