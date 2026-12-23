#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

// 11 counters from SYS_reapstat:
// 0 exit, 1 close_fd, 2 iput_cwd, 3 reparent_calls, 4 reparent_children,
// 5 zombie, 6 freeproc, 7 wait_reaped, 8 wakeup_parent, 9 zombie_now, 10 used_now.
static void
snap(const char *name)
{
  uint v[11];
  if (reapstat(v) < 0) {
    printf("XO037_SNAP_FAIL %s\n", name);
    exit(1);
  }
  printf("XO037_SNAP %s", name);
  for (int i = 0; i < 11; i++)
    printf(" %u", v[i]);
  printf("\n");
}

int
main(void)
{
  snap("s0_start");

  // S1: three children exit without being waited; parent holds zombie slots.
  for (int i = 0; i < 3; i++) {
    int pid = fork();
    if (pid < 0) {
      printf("XO037_S1_FORK_FAIL\n");
      exit(1);
    }
    if (pid == 0)
      exit(0);
  }
  pause(30);
  snap("s1_zombies");
  for (int i = 0; i < 3; i++) {
    int status = 0;
    wait(&status);
  }
  snap("s1_reaped");

  // S2: child exits with an extra fd open; exit() must close all ofile[] entries.
  int pid2 = fork();
  if (pid2 < 0) {
    printf("XO037_S2_FORK_FAIL\n");
    exit(1);
  }
  if (pid2 == 0) {
    int fd = open("README", 0);
    printf("XO037_S2_CHILD pid=%d fd=%d\n", getpid(), fd);
    exit(0); // deliberately no close(fd)
  }
  pause(10);
  {
    int status = 0;
    int wp = wait(&status);
    printf("XO037_S2_REAP pid=%d exit=%d\n", wp, status >> 8);
  }
  snap("s2_after");

  // S3: child exits before grandchild -> grandchild reparented to init and reaped there.
  int pid3 = fork();
  if (pid3 < 0) {
    printf("XO037_S3_FORK_FAIL\n");
    exit(1);
  }
  if (pid3 == 0) {
    int gpid = fork();
    if (gpid < 0) {
      printf("XO037_S3_GFORK_FAIL\n");
      exit(1);
    }
    if (gpid == 0) {
      pause(20);
      printf("XO037_S3_GRANDCHILD pid=%d\n", getpid());
      exit(0);
    }
    printf("XO037_S3_CHILD pid=%d grandchild=%d\n", getpid(), gpid);
    exit(0);
  }
  {
    int status = 0;
    int wp = wait(&status);
    printf("XO037_S3_REAP pid=%d exit=%d\n", wp, status >> 8);
  }
  pause(50);
  snap("s3_orphan");

  printf("XO037_DONE\n");
  exit(0);
}
