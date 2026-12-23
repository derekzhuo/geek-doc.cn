#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

#define PGSIZE 4096UL
#define MAXVA (1UL << 38)
#define TRAMPOLINE (MAXVA - PGSIZE)
#define TRAPFRAME (TRAMPOLINE - PGSIZE)

static volatile char marker_buf[64];

static void
dump_pte(const char *role, int pid, const char *who, int op, uint64 va)
{
  uint64 pte = ptprobe(op, va);
  uint64 flags = pte & 0x3FF;
  uint64 pa = 0;

  if (pte != 0 && pte != (uint64)-1 && (flags & 1))
    pa = ((pte >> 10) & 0xFFFFFFFFFFFUL) << 12;
  printf("XO015_PTE role=%s pid=%d who=%s va=0x%lx pte=0x%lx pa=0x%lx flags=0x%lx V=%d R=%d W=%d X=%d U=%d\n",
         role, pid, who, va, pte, pa, flags,
         (int)(flags & 1), (int)((flags >> 1) & 1),
         (int)((flags >> 2) & 1), (int)((flags >> 3) & 1),
         (int)((flags >> 4) & 1));
}

static void
dump_pair(const char *role, int pid, uint64 va)
{
  dump_pte(role, pid, "user", 0, va);
  dump_pte(role, pid, "kernel", 1, va);
}

static void
dump_layout(const char *role, int pid)
{
  uint64 trapframe = ptprobe(2, 0);
  uint64 kstack = ptprobe(3, 0);
  uint64 sz = ptprobe(4, 0);
  uint64 upt = ptprobe(5, 0);
  uint64 kpt = ptprobe(6, 0);
  uint64 tramp = ptprobe(7, 0);

  printf("XO015_META role=%s pid=%d sz=0x%lx trapframe=0x%lx kstack=0x%lx user_pt=0x%lx kernel_pt=0x%lx trampoline=0x%lx\n",
         role, pid, sz, trapframe, kstack, upt, kpt, tramp);

  dump_pair(role, pid, TRAMPOLINE);
  dump_pair(role, pid, TRAPFRAME);
  dump_pair(role, pid, TRAMPOLINE - 3 * PGSIZE);
  dump_pte(role, pid, "user", 0, 0);
  dump_pte(role, pid, "user", 0, sz - 2 * PGSIZE);
  dump_pte(role, pid, "user", 0, sz - PGSIZE);
  dump_pte(role, pid, "user", 0, ((uint64)marker_buf) & ~(PGSIZE - 1));
  dump_pte(role, pid, "kernel", 1, TRAMPOLINE - 2 * PGSIZE);
  dump_pte(role, pid, "kernel", 1, TRAMPOLINE - 4 * PGSIZE);
  dump_pte(role, pid, "kernel", 1, TRAMPOLINE - 5 * PGSIZE);
  dump_pte(role, pid, "kernel", 1, kstack);
  dump_pte(role, pid, "kernel", 1, kstack - PGSIZE);
  dump_pte(role, pid, "kernel", 1, kstack + PGSIZE);
  dump_pte(role, pid, "kernel", 1, trapframe);
  dump_pte(role, pid, "kernel", 1, tramp);
}

static void
run_fault(const char *role, uint64 va)
{
  int pid, status;
  volatile uint64 target = va;

  if (fork() == 0) {
    uint64 v;
    printf("XO015_TOUCH role=%s pid=%d va=0x%lx\n", role, getpid(), va);
    v = *(volatile uint64 *)target;
    printf("XO015_SURVIVED role=%s pid=%d read=0x%lx\n", role, getpid(), v);
    exit(9);
  }
  pid = wait(&status);
  printf("XO015_WAIT role=parent child=%s pid=%d status=%d\n", role, pid,
         status);
}

static void
run_valid(void)
{
  int pid, status;

  if (fork() == 0) {
    volatile uint64 slot = 0x1122334455667788UL;
    uint64 v = slot;
    slot = v ^ 1;
    printf("XO015_VALID pid=%d read=0x%lx write=0x%lx\n", getpid(), v,
           (uint64)slot);
    exit(0);
  }
  pid = wait(&status);
  printf("XO015_WAIT role=parent child=c_valid pid=%d status=%d\n", pid,
         status);
}

int
main(void)
{
  int pid = getpid();
  int cpid, status;

  dump_layout("parent", pid);

  if (fork() == 0) {
    dump_layout("child1", getpid());
    exit(0);
  }
  cpid = wait(&status);
  printf("XO015_WAIT role=parent child=child1 pid=%d status=%d\n", cpid,
         status);

  if (fork() == 0) {
    dump_layout("child2", getpid());
    exit(0);
  }
  cpid = wait(&status);
  printf("XO015_WAIT role=parent child=child2 pid=%d status=%d\n", cpid,
         status);

  run_fault("f_trapframe", TRAPFRAME);
  run_fault("f_trampoline", TRAMPOLINE);
  run_fault("f_guard", ptprobe(4, 0) - 2 * PGSIZE);
  run_valid();

  printf("XO015_DONE pid=%d\n", pid);
  exit(0);
}
