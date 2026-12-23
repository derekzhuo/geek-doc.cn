#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

// 17 counters from SYS_fktstat:
// 0 fork, 1 fork_fail, 2 exec, 3 exec_ok, 4 exec_fail, 5 exec_arg_fail,
// 6 wait, 7 wait_reaped, 8 wait_nokid, 9 exit,
// 10 last_fork_pid, 11 last_exec_pid, 12 last_exec_ret,
// 13 last_wait_pid, 14 last_wait_status, 15 last_exit_pid, 16 last_exit_status.
static uint snapv[17];

static void
capture(void)
{
  if (fktstat(snapv) < 0) {
    printf("XO042_SNAP_FAIL\n");
    exit(1);
  }
}

static void
dump(const char *name)
{
  printf("XO042_SNAP %s", name);
  for (int i = 0; i < 17; i++)
    printf(" %u", snapv[i]);
  printf("\n");
}

int
main(void)
{
  capture();
  dump("s0_start");

  // S1: fork -> child execs echo -> wait reaps.
  int pid = fork();
  if (pid == 0) {
    char *argv[] = {"echo", "XO042_ECHO_CHILD", 0};
    exec("echo", argv);
    printf("XO042_S1_EXEC_FAILED\n");
    exit(9);
  }
  int st = 0;
  int wp = wait(&st);
  printf("XO042_S1_WAIT pid=%d forkpid=%d status=%d\n", wp, pid, st);
  capture();
  dump("s1_echo");

  // S2: fork -> child exec of missing program fails -> child exits(7) -> wait.
  pid = fork();
  if (pid == 0) {
    char *argv[] = {"nosuch", "x", 0};
    int r = exec("nosuch", argv);
    printf("XO042_S2_CHILD exec=%d\n", r);
    exit(7);
  }
  st = 0;
  wp = wait(&st);
  printf("XO042_S2_WAIT pid=%d forkpid=%d status=%d\n", wp, pid, st);
  capture();
  dump("s2_execfail");

  // S3: fork -> child exits(0) without exec -> wait.
  pid = fork();
  if (pid == 0)
    exit(0);
  st = 0;
  wp = wait(&st);
  printf("XO042_S3_WAIT pid=%d forkpid=%d status=%d\n", wp, pid, st);
  capture();
  dump("s3_forkexit");

  // S4: wait() with no children returns -1.
  int nr = wait(&st);
  printf("XO042_S4_WAIT ret=%d\n", nr);
  capture();
  dump("s4_nokid");

  printf("XO042_DONE\n");
  exit(0);
}
