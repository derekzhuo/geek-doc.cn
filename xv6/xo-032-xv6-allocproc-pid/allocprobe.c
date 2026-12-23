#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

// 10 counters from SYS_allocstat:
// 0 calls, 1 scan, 2 hit, 3 pid, 4 trapframe, 5 pagetable,
// 6 fail, 7 last_slot, 8 last_pid, 9 self_pid.
static void
snap(const char *name)
{
  uint v[10];
  if (allocstat(v) < 0) {
    printf("XO032_SNAP_FAIL %s\n", name);
    exit(1);
  }
  printf("XO032_SNAP %s", name);
  for (int i = 0; i < 10; i++)
    printf(" %u", v[i]);
  printf("\n");
}

int
main(void)
{
  snap("s0_start");

  // S1: four short-lived children, reaped one by one.
  for (int i = 0; i < 4; i++) {
    int pid = fork();
    if (pid < 0) {
      printf("XO032_S1_FORK_FAIL\n");
      exit(1);
    }
    if (pid == 0)
      exit(0);
    int status = 0;
    int wp = wait(&status);
    printf("XO032_S1_REAP i=%d pid=%d exit=%d\n", i, wp, status >> 8);
    char tag[12];
    tag[0] = 's'; tag[1] = '1'; tag[2] = '_'; tag[3] = 'w'; tag[4] = '0' + i; tag[5] = 0;
    snap(tag);
  }

  // S2: two live children hold slots simultaneously.
  for (int i = 0; i < 2; i++) {
    int pid = fork();
    if (pid < 0) {
      printf("XO032_S2_FORK_FAIL\n");
      exit(1);
    }
    if (pid == 0) {
      pause(40);
      exit(0);
    }
    printf("XO032_S2_FORK i=%d pid=%d\n", i, pid);
  }
  snap("s2_two_alive");
  for (int i = 0; i < 2; i++) {
    int status = 0;
    wait(&status);
  }
  snap("s2_after");

  // S3: lowest UNUSED slot reuse after all short-lived children are reaped.
  int pid = fork();
  if (pid < 0) {
    printf("XO032_S3_FORK_FAIL\n");
    exit(1);
  }
  if (pid == 0)
    exit(0);
  int status = 0;
  wait(&status);
  snap("s3_reuse");

  printf("XO032_DONE\n");
  exit(0);
}
