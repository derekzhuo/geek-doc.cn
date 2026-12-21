set pagination off
set confirm off
set architecture riscv:rv64
file kernel/kernel
target remote 127.0.0.1:1234

printf "\n=== CHECK 0: connected to QEMU gdbstub ===\n"
info registers pc sp tp satp mstatus

break main
continue
printf "\n=== CHECK 1: breakpoint at main ===\n"
info registers pc sp tp
bt 2
x/4i $pc

next
printf "\n=== CHECK 2: next source line in main ===\n"
info registers pc
x/4i $pc

stepi
printf "\n=== CHECK 3: stepi advances exactly one instruction ===\n"
info registers pc
x/4i $pc

# SYS_read is 5 in this xv6 commit's kernel/syscall.h.
break syscall if cpus[0].proc != 0 && cpus[0].proc->trapframe != 0 && cpus[0].proc->trapframe->a7 == 5
continue
printf "\n=== CHECK 4: syscall() entered for SYS_read ===\n"
set $p = cpus[0].proc
printf "cpus[0].proc = %p\n", $p
p $p->pid
p $p->name
p/x $p->trapframe->a7
p/x $p->trapframe->a0
p/x $p->trapframe->a1
p/x $p->trapframe->a2
p/x $p->trapframe->epc
printf "READ_SYSCALL pid=%d name=%s a7=%ld tf.a0=%ld tf.a1=0x%lx tf.a2=%ld tf.epc=0x%lx\n", $p->pid, $p->name, $p->trapframe->a7, $p->trapframe->a0, $p->trapframe->a1, $p->trapframe->a2, $p->trapframe->epc
info registers pc ra sp sepc scause sstatus satp
bt 4

break sys_read
continue
printf "\n=== CHECK 5: sys_read() C entry ===\n"
set $p = cpus[0].proc
p $p->pid
p $p->name
p $p->state
p/x $p->kstack
p/x $p->sz
p/x $p->pagetable
p/x $p->trapframe
p/x $p->trapframe->epc
p/x $p->trapframe->a7
p/x $p->trapframe->a0
p/x $p->trapframe->a1
p/x $p->trapframe->a2
p/x $p->ofile[0]
p ((struct file *)$p->ofile[0])->type
printf "SYS_READ_ENTRY pid=%d state=%d kstack=0x%lx sz=%ld pagetable=0x%lx trapframe=0x%lx epc=0x%lx fd0_type=%d\n", $p->pid, $p->state, $p->kstack, $p->sz, $p->pagetable, $p->trapframe, $p->trapframe->epc, ((struct file *)$p->ofile[0])->type
info registers pc ra sp a0 a1 a2 a7
bt 4
list

next
printf "\n=== CHECK 6: next finishes prologue, before argaddr ===\n"
info registers pc
p/x p
list

next
printf "\n=== CHECK 7: after argaddr, before argint; p is valid ===\n"
info registers pc
p/x p
p n
list

next
printf "\n=== CHECK 8: after argint, before argfd; p and n are valid ===\n"
info registers pc
p/x p
p n
printf "READ_ARGS_AFTER_FETCH p=0x%lx n=%d\n", p, n
list

printf "\n=== CHECK 9: proc array and current CPU ===\n"
p/x $tp
p/x cpus[0].proc
p/x &proc
p proc[0].pid
p proc[0].state
p proc[0].name
p proc[1].state
printf "PROC_ARRAY current=%p base=%p init_pid=%d init_state=%d init_name=%s slot1_state=%d\n", cpus[0].proc, &proc, proc[0].pid, proc[0].state, proc[0].name, proc[1].state
info threads

printf "\n=== DONE: detach and quit ===\n"
quit
