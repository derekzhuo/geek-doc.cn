//
// Exercise the three real page-fault families in stock xv6:
//   A. direct user access to a kernel/high virtual address
//   B. stack overflow touching the user stack guard page
//   C. invalid user pointers passed to read()/write()
// Each scenario runs in a separate child so a killed child does not stop the run.
//

#include "kernel/fcntl.h"
#include "kernel/param.h"
#include "kernel/types.h"
#include "user/user.h"

#define PGSIZE   4096
#define TRAPFRAME 0x3fffffe000ULL
#define MAGIC    0x5a5a5a5a5a5a5a5aULL
#define FILEDATA 0x6120736920367678ULL // first 8 bytes of README: "xv6 is a"

static char *names[] = {
  "high-trapframe-load",
  "high-trapframe-store",
  "lazy-heap-load",
  "above-sz-load",
  "stack-guard-overflow",
  "syscall-write-lazy",
  "syscall-write-trapframe",
  "syscall-read-trapframe",
  "syscall-read-lazy",
};

#define NCASES (sizeof(names) / sizeof(names[0]))

// Deliberately spill the stack until the guard page stops us.
//volatile char buf[1024] forces a real stack frame and real stores.
__attribute__((noinline)) static void
spill_stack(int depth)
{
  volatile char buf[1024];
  buf[0] = (char)depth;
  buf[sizeof(buf) - 1] = (char)depth;
  if (depth < 64)
    spill_stack(depth + 1);
  buf[sizeof(buf) / 2] = (char)depth;
}

static uint64
stack_pointer(void)
{
  uint64 sp;
  __asm__ volatile("mv %0, sp" : "=r"(sp));
  return sp;
}

int
main(void)
{
  for (int i = 0; i < (int)NCASES; i++) {
    char *name = names[i];
    printf("XO019 BEGIN name=%s\n", name);
    int pid = fork();
    if (pid < 0) {
      printf("XO019 FORK_FAIL name=%s\n", name);
      exit(1);
    }
    if (pid == 0) {
      volatile uint64 probe;
      uint64 va, sp, guard;

      switch (i) {
      case 0: // direct load from the kernel's TRAPFRAME page
        printf("XO019 SCENARIO=%s STEP=target va=0x%lx\n", name,
               (uint64)TRAPFRAME);
        probe = *(volatile uint64 *)TRAPFRAME;
        printf("XO019 SCENARIO=%s STEP=access after=0x%lx\n", name,
               (uint64)probe);
        break;

      case 1: // direct store to the kernel's TRAPFRAME page
        printf("XO019 SCENARIO=%s STEP=target va=0x%lx\n", name,
               (uint64)TRAPFRAME);
        *(volatile uint64 *)TRAPFRAME = MAGIC;
        printf("XO019 SCENARIO=%s STEP=access after=0x%lx\n", name,
               (uint64)MAGIC);
        break;

      case 2: // lazy heap page: va < sz, PTE_V == 0, vmfault fills a zero page
        va = (uint64)sbrklazy(PGSIZE);
        printf("XO019 SCENARIO=%s STEP=base va=0x%lx\n", name, va);
        probe = *(volatile uint64 *)va;
        printf("XO019 SCENARIO=%s STEP=access after=0x%lx\n", name,
               (uint64)probe);
        break;

      case 3: // first byte beyond sz: va >= sz, vmfault rejects
        va = (uint64)sbrklazy(PGSIZE) + PGSIZE;
        printf("XO019 SCENARIO=%s STEP=target va=0x%lx\n", name, va);
        probe = *(volatile uint64 *)va;
        printf("XO019 SCENARIO=%s STEP=access after=0x%lx\n", name,
               (uint64)probe);
        break;

      case 4: // real stack overflow into the guard page below the stack
        sp = stack_pointer();
        guard = (sp & ~(PGSIZE - 1)) - USERSTACK * PGSIZE;
        printf("XO019 SCENARIO=%s STEP=guard va=0x%lx sp=0x%lx\n", name,
               guard, sp);
        spill_stack(0);
        printf("XO019 SCENARIO=%s STEP=overflow RESULT=NOT_HIT\n", name);
        exit(9);
        break;

      case 5: { // write() with a lazy heap pointer: copyin + vmfault fills page
        char *buf = sbrklazy(PGSIZE);
        int fd = open("xo019.tmp", O_CREATE | O_WRONLY | O_TRUNC);
        printf("XO019 SCENARIO=%s STEP=base va=0x%lx fd=%d\n", name,
               (uint64)buf, fd);
        int rc = write(fd, buf, 8);
        probe = *(volatile uint64 *)buf;
        printf("XO019 SCENARIO=%s STEP=access rc=%d after=0x%lx\n", name, rc,
               (uint64)probe);
        close(fd);
        break;
      }

      case 6: { // write() with TRAPFRAME pointer: copyin -> vmfault -> -1
        int fd = open("xo019.tmp", O_CREATE | O_WRONLY | O_TRUNC);
        printf("XO019 SCENARIO=%s STEP=base va=0x%lx fd=%d\n", name,
               (uint64)TRAPFRAME, fd);
        int rc = write(fd, (void *)TRAPFRAME, 8);
        printf("XO019 SCENARIO=%s STEP=access rc=%d\n", name, rc);
        close(fd);
        break;
      }

      case 7: { // read() with TRAPFRAME pointer: copyout -> vmfault -> -1
        int fd = open("README", O_RDONLY);
        printf("XO019 SCENARIO=%s STEP=base va=0x%lx fd=%d\n", name,
               (uint64)TRAPFRAME, fd);
        int rc = read(fd, (void *)TRAPFRAME, 8);
        printf("XO019 SCENARIO=%s STEP=access rc=%d\n", name, rc);
        close(fd);
        break;
      }

      case 8: { // read() with a lazy heap pointer: copyout + vmfault fills page
        char *buf = sbrklazy(PGSIZE);
        int fd = open("README", O_RDONLY);
        printf("XO019 SCENARIO=%s STEP=base va=0x%lx fd=%d\n", name,
               (uint64)buf, fd);
        int rc = read(fd, buf, 8);
        probe = *(volatile uint64 *)buf;
        printf("XO019 SCENARIO=%s STEP=access rc=%d after=0x%lx\n", name, rc,
               (uint64)probe);
        close(fd);
        break;
      }

      default:
        exit(2);
      }
      exit(0);
    }

    int status;
    int child = wait(&status);
    printf("XO019 PARENT name=%s child=%d status=%d\n", name, child, status);
  }

  printf("XO019 ALL_SCENARIOS_DONE\n");
  exit(0);
}
