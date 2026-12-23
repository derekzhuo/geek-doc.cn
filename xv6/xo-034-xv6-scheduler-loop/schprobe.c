#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

// 16 counters from SYS_schstat:
// 0 rounds, 1 scan, 2 pick, 3 wfi, 4 active,
// 5 first_slot, 6 last_slot, 7 last_pid, 8..15 slot_count[0..7].
static void
snap(const char *name)
{
  uint v[16];
  if (schstat(v) < 0) {
    printf("XO034_SNAP_FAIL %s\n", name);
    exit(1);
  }
  printf("XO034_SNAP %s", name);
  for (int i = 0; i < 16; i++)
    printf(" %u", v[i]);
  printf("\n");
}

int
main(void)
{
  snap("s0_start");

  // S1: three short-lived children; slot 3/4/5 get picked while alive.
  for (int i = 0; i < 3; i++) {
    int pid = fork();
    if (pid < 0) {
      printf("XO034_S1_FORK_FAIL\n");
      exit(1);
    }
    if (pid == 0) {
      pause(15);
      exit(0);
    }
    printf("XO034_S1_FORK i=%d pid=%d\n", i, pid);
  }
  pause(5);
  snap("s1_live");
  for (int i = 0; i < 3; i++) {
    int status = 0;
    int wp = wait(&status);
    printf("XO034_S1_REAP i=%d pid=%d exit=%d\n", i, wp, status >> 8);
  }
  snap("s1_reaped");

  // S2: two live children with different pause windows.
  for (int i = 0; i < 2; i++) {
    int pid = fork();
    if (pid < 0) {
      printf("XO034_S2_FORK_FAIL\n");
      exit(1);
    }
    if (pid == 0) {
      pause(i == 0 ? 5 : 10);
      exit(0);
    }
    printf("XO034_S2_FORK i=%d pid=%d\n", i, pid);
  }
  pause(2);
  snap("s2_live");
  for (int i = 0; i < 2; i++) {
    int status = 0;
    wait(&status);
  }
  snap("s2_reaped");

  // S3: parent-only idle ticks; no child slots should gain new picks.
  for (int i = 0; i < 3; i++)
    pause(1);
  snap("s3_idle");

  printf("XO034_DONE\n");
  exit(0);
}
