#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

// Counter order returned by SYS_slpstat (24 uints):
// 0 prepare, 1 sleep_sleeping, 2 sleep_skip,
// 3 wakeup_calls, 4 wakeup_cleared, 5 wakeup_woken,
// 6 wakeup_max_woken, 7 wakeup_multi, 8 wakeup_no_waiter,
// 9..13 sleep_tag[0..4], 14..18 wakeup_tag[0..4], 19..23 woken_tag[0..4].
// Tag: 0=OTHER 1=PIPE_W 2=PIPE_R 3=CONS 4=WAIT
static void
snap(const char *name)
{
  uint v[24];
  if (slpstat(v) < 0) {
    printf("XO036_SNAP_FAIL %s\n", name);
    exit(1);
  }
  printf("XO036_SNAP %s", name);
  for (int i = 0; i < 24; i++)
    printf(" %u", v[i]);
  printf("\n");
}

static void
s1_pipe_backpressure(void)
{
  int p[2];
  if (pipe(p) < 0) {
    printf("XO036_S1_PIPE_FAIL\n");
    exit(1);
  }
  int pid = fork();
  if (pid < 0) {
    printf("XO036_S1_FORK_FAIL\n");
    exit(1);
  }
  if (pid == 0) {
    close(p[0]);
    char buf[600];
    for (int i = 0; i < 600; i++)
      buf[i] = 'A' + (i % 26);
    int w = write(p[1], buf, 600);
    printf("XO036_S1_CHILD w=%d\n", w);
    close(p[1]);
    exit(0);
  }
  close(p[1]);
  pause(30);
  snap("s1_writer_sleeping");

  char out[600];
  int r = 0;
  while (r < 600) {
    int n = read(p[0], out + r, 16);
    if (n <= 0)
      break;
    r += n;
  }
  out[4] = 0;
  printf("XO036_S1_READ r=%d first=%s\n", r, out);
  int status = 0;
  int wp = wait(&status);
  printf("XO036_S1_REAP pid=%d exit=%d\n", wp, status >> 8);
  close(p[0]);
  snap("s1_after");
}

static void
s2_thundering_herd(void)
{
  int p[2];
  if (pipe(p) < 0) {
    printf("XO036_S2_PIPE_FAIL\n");
    exit(1);
  }
  for (int i = 0; i < 3; i++) {
    int cid = fork();
    if (cid < 0) {
      printf("XO036_S2_FORK_FAIL\n");
      exit(1);
    }
    if (cid == 0) {
      close(p[1]);
      char b[8];
      for (int j = 0; j < 8; j++)
        b[j] = 0;
      int n = read(p[0], b, 4);
      if (n > 0)
        b[n] = 0;
      printf("XO036_S2_READER pid=%d n=%d data=%s\n", getpid(), n, b);
      close(p[0]);
      exit(0);
    }
  }
  close(p[0]);
  pause(40);
  snap("s2_three_sleepers");

  int w = write(p[1], "OK", 2);
  printf("XO036_S2_WRITE w=%d\n", w);
  pause(60);
  snap("s2_after_wake");

  close(p[1]);
  for (int i = 0; i < 3; i++) {
    int status = 0;
    wait(&status);
  }
  snap("s2_after_eof");
}

static void
s3_wait_reap(void)
{
  int cid = fork();
  if (cid < 0) {
    printf("XO036_S3_FORK_FAIL\n");
    exit(1);
  }
  if (cid == 0) {
    pause(15);
    printf("XO036_S3_CHILD pid=%d\n", getpid());
    exit(7);
  }
  int status = 0;
  int pid = wait(&status);
  printf("XO036_S3_WAIT pid=%d status=%d exit=%d\n", pid, status, status >> 8);
  snap("s3_after_reap");
}

int
main(void)
{
  snap("s0_start");
  s1_pipe_backpressure();
  s2_thundering_herd();
  s3_wait_reap();
  printf("XO036_DONE\n");
  exit(0);
}
