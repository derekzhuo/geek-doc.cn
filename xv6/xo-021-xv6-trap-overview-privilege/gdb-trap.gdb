set pagination off
set confirm off
set architecture riscv:rv64
file kernel/kernel
target remote 127.0.0.1:1234

printf "\n=== CHECK 0: attach, CPU halted in kernel scheduler ===\n"
info registers pc sp tp satp sstatus stvec

# Only arm uservec first: the shell's blocked read will wake and return
# without stopping, then its next read ecall enters uservec fresh.
break *0x3ffffff000

printf "=== TRIGGER: feed ls + newline to the serial console ===\n"
shell sh -c 'printf "ls\n" > /tmp/xo021-serial.in'
continue

printf "\n=== CHECK 1: uservec entry, hardware trap done, satp still user page table ===\n"
info registers pc sp tp a0 a7 satp sstatus stvec sepc scause stval sscratch
bt 2
x/4i $pc
printf "-- trapframe @TRAPFRAME before software save --\n"
x/36gx 0x3fffffe000

stepi
printf "\n=== CHECK 2: after csrw sscratch,a0 ===\n"
info registers pc a0 sscratch

while $pc != 0x3ffffff07e
  stepi
end
printf "\n=== CHECK 3: uservec after saving 31 regs and a0, before stack switch ===\n"
info registers pc a0 sp tp t0 t1 sscratch
x/36gx 0x3fffffe000

stepi
printf "\n=== CHECK 4: after ld sp,8(a0) ===\n"
info registers pc sp tp a0

stepi
printf "\n=== CHECK 5: after ld tp,32(a0) ===\n"
info registers pc tp

stepi
printf "\n=== CHECK 6: after ld t0,16(a0) ===\n"
info registers pc t0

stepi
printf "\n=== CHECK 7: after ld t1,0(a0) ===\n"
info registers pc t1

stepi
printf "\n=== CHECK 8: sfence.vma before satp write ===\n"
info registers pc satp

stepi
printf "\n=== CHECK 9: after csrw satp,t1 ===\n"
info registers pc satp

stepi
printf "\n=== CHECK 10: after second sfence.vma ===\n"
info registers pc satp

stepi
printf "\n=== CHECK 11: after jalr t0, now at usertrap entry ===\n"
info registers pc sp a0 ra satp sstatus stvec sepc scause stval
x/4i $pc
set $p = cpus[0].proc
printf "pid=%d name=%s\n", $p->pid, $p->name
p/x $p->trapframe
p/x $p->kstack
p/x $p->pagetable
p/x $p->trapframe->epc
p/x $p->trapframe->a7
p/x $p->trapframe->a0
p/x $p->trapframe->a1
p/x $p->trapframe->a2

break prepare_return
continue
printf "\n=== CHECK 12: prepare_return entry ===\n"
info registers pc sp a0 satp sstatus stvec sepc scause stval
p/x $p->trapframe->epc
p/x $p->trapframe->a7
p/x $p->trapframe->a0
p/x $p->trapframe->a1
p/x $p->trapframe->a2

tbreak *0x8000248a
continue
printf "\n=== CHECK 13: prepare_return just before w_stvec ===\n"
info registers pc stvec sstatus sepc
stepi
printf "\n=== CHECK 14: after w_stvec ===\n"
info registers pc stvec

tbreak *0x800024c6
continue
printf "\n=== CHECK 15: just before w_sepc ===\n"
info registers pc stvec sstatus sepc
stepi
printf "\n=== CHECK 16: after w_sepc ===\n"
info registers pc stvec sstatus sepc
printf "-- trapframe kernel fields after prepare_return --\n"
x/5gx $p->trapframe
p/x $p->kstack + 4096

break *0x3ffffff09c
continue
printf "\n=== CHECK 17: userret entry, a0 = user satp, kernel page table still active ===\n"
info registers pc sp a0 satp sstatus stvec sepc scause

stepi
printf "\n=== CHECK 18: after fence.i ===\n"
info registers pc satp
stepi
printf "\n=== CHECK 19: after sfence.vma ===\n"
info registers pc satp
stepi
printf "\n=== CHECK 20: after csrw satp,a0 ===\n"
info registers pc satp
stepi
printf "\n=== CHECK 21: after second sfence.vma ===\n"
info registers pc satp

stepi
stepi
stepi
printf "\n=== CHECK 22: a0 = TRAPFRAME, before register restore ===\n"
info registers pc a0 sp satp
printf "-- trapframe at TRAPFRAME from user page table --\n"
x/36gx 0x3fffffe000

disable 1
disable 5
while $pc != 0x3ffffff120
  stepi
end
printf "\n=== CHECK 23: at sret, registers restored ===\n"
info registers pc sp ra gp tp a0 a7 sstatus sepc satp stvec
x/i $pc
tbreak *$sepc
continue
printf "\n=== CHECK 24: after sret, back in user mode ===\n"
info registers pc sp a0 a7 sstatus sepc satp stvec
x/2i $pc

detach
quit
