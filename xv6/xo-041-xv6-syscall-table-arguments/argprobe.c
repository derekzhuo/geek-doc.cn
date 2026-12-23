#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

// 16 counters from SYS_argstat:
// 0 dispatch, 1 handled, 2 unknown, 3 argint, 4 argaddr, 5 argstr,
// 6 argstr_fail, 7 write, 8 getpid, 9 open, 10 read, 11 close,
// 12 last_wfd, 13 last_wlen, 14 last_wret, 15 last_unknown.
static uint snapv[16];

static void
capture(void)
{
  if (argstat(snapv) < 0) {
    printf("XO041_SNAP_FAIL\n");
    exit(1);
  }
}

static void
dump(const char *name)
{
  printf("XO041_SNAP %s", name);
  for (int i = 0; i < 16; i++)
    printf(" %u", snapv[i]);
  printf("\n");
}

static int
raw_ecall(int num)
{
  register uint a7 asm("a7") = num;
  register int a0 asm("a0") = 0;
  asm volatile("ecall" : "+r"(a0) : "r"(a7) : "memory");
  return a0;
}

int
main(void)
{
  char buf[8];

  capture();
  dump("s0_start");

  // S1: one known 3-byte write, then capture before any printf.
  write(1, "ARG", 3);
  capture();
  dump("s1_write");

  // S2: three getpid calls through the syscall table.
  getpid();
  getpid();
  getpid();
  capture();
  dump("s2_getpid");

  // S3: open / read / close a regular file.
  int fd = open("README", 0);
  printf("XO041_S3_FD fd=%d\n", fd);
  int r = read(fd, buf, 4);
  buf[4] = 0;
  close(fd);
  capture();
  dump("s3_file");

  // S4: bad user pointer in the path argument of open.
  int bad = open((char *)0x3fffffe000, 0);
  printf("XO041_S4_BAD ret=%d\n", bad);
  capture();
  dump("s4_badptr");

  // S5: unassigned syscall number 99 hits the unknown branch.
  int unk = raw_ecall(99);
  printf("XO041_S5_UNK ret=%d r=%d\n", unk, r);
  capture();
  dump("s5_unknown");

  printf("XO041_DONE\n");
  exit(0);
}
