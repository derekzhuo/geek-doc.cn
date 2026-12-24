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
p/x cpus[0].proc

break kernelvec
continue
printf "\n=== CHECK 1: kernel-mode timer trap enters kernelvec ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch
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
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch
set $p = (struct proc *)cpus[0].proc
p/x $p->pid
p/x $p->trapframe
p/x $p->kstack
p/x $p->trapframe->epc
p/x (unsigned long)$sp
continue
printf "\n=== CHECK 3: userret entry, a0 carries user satp ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch a0
p/x (unsigned long)$sp
p/x $p->trapframe->kernel_satp
p/x $p->trapframe->kernel_sp
p/x $p->trapframe->kernel_trap
p/x $p->trapframe->kernel_hartid
p/x $p->trapframe->epc
set $user_epc = (unsigned long)$p->trapframe->epc

printf "\n=== CHECK 4: step to sret (pc=0x3ffffff120) ===\n"
set $i = 0
set $sretpc = 0
while $i < 45
  stepi
  set $i = $i + 1
  if (unsigned long)$pc == 0x3ffffff120
    set $sretpc = $i
    loop_break
  end
end
printf "SRET_STEP=%d SRET_PC=%#lx\n", $sretpc, (unsigned long)$pc
printf "\n=== CHECK 5: after sret, back in user mode at 0xc4c ===\n"
tbreak *$user_epc
continue
printf "AFTER_SRET pc=%#lx sp=%#lx tp=%#lx satp=%#lx stvec=%#lx sstatus=%#lx sepc=%#lx scause=%#lx stval=%#lx sscratch=%#lx a0=%#lx a7=%#lx\n", (unsigned long)$pc, (unsigned long)$sp, (unsigned long)$tp, (unsigned long)$satp, (unsigned long)$stvec, (unsigned long)$sstatus, (unsigned long)$sepc, (unsigned long)$scause, (unsigned long)$stval, (unsigned long)$sscratch, (unsigned long)$a0, (unsigned long)$a7
x/i $pc
x/i 0xc48

delete breakpoints
break *0xc48
continue
printf "\n=== CHECK 6: before next ecall (pc=0xc48, user mode) ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch a0 a1 a2 a7
x/i $pc
delete breakpoints
break *0x3ffffff000
continue
printf "\n=== CHECK 7: after executing ecall, hardware filled CSRs, pc=uservec ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch a0 a1 a2 a7
x/i $pc
set $k = 0
set $hit = 0
while $k < 20
  continue
  set $k = $k + 1
  printf "UV %02d pc=%#lx a7=%#lx a0=%#lx sepc=%#lx scause=%#lx stval=%#lx stvec=%#lx sscratch=%#lx sstatus=%#lx\n", $k, (unsigned long)$pc, (unsigned long)$a7, (unsigned long)$a0, (unsigned long)$sepc, (unsigned long)$scause, (unsigned long)$stval, (unsigned long)$stvec, (unsigned long)$sscratch, (unsigned long)$sstatus
  if (unsigned long)$a0 != 0
    set $hit = $k
    loop_break
  end
end
printf "FIRST_NONZERO_A0_UV=%d\n", $hit
printf "\n=== CHECK 8: uservec entry for a syscall with nonzero a0 ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch a0 a1 a2 a7
x/i $pc
stepi
printf "\n=== CHECK 9: after uservec csrw sscratch,a0 ===\n"
info registers pc t0 sscratch a0 satp
stepi
stepi
stepi
printf "\n=== CHECK 10: after li a0,TRAPFRAME (3 insns), before csrr ===\n"
info registers pc t0 sscratch a0 satp
x/gx 0x3fffffe070
tbreak *0x3ffffff076
continue
stepi
printf "\n=== CHECK 11: after csrr t0,sscratch ===\n"
info registers pc t0 sscratch a0 satp
stepi
printf "\n=== CHECK 12: after sd t0,112(a0) ===\n"
info registers pc t0 sscratch a0 satp
x/gx 0x3fffffe070
break usertrap
break prepare_return
break *0x3ffffff09c
continue
printf "\n=== CHECK 13: usertrap entry (stvec still trampoline) ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch a0 a7
bt 3
continue
printf "\n=== CHECK 14: prepare_return entry, second pass ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch a0
continue
printf "\n=== CHECK 15: userret entry, second pass ===\n"
info registers pc sp tp satp stvec sstatus sepc scause stval sscratch a0
delete breakpoints
detach
quit
