set pagination off
set confirm off
file kernel/kernel
target remote :33442

break kvminit
continue
printf "AT kvminit: kmem.freelist=%p stvec=%#lx satp=%#lx\n", kmem.freelist, $stvec, $satp

break kernel/vm.c:27
continue
printf "AFTER first kalloc: kpgtbl=%p kmem.freelist=%p\n", kpgtbl, kmem.freelist
printf "BEFORE memset: stvec=%#lx satp=%#lx pc=%#lx\n", $stvec, $satp, $pc
x/3i $pc
quit
