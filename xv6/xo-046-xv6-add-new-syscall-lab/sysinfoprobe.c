#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

static void
show(const char *tag, struct sysinfo *s)
{
  printf("XO046_SNAP %s uptime=%lu freepages=%lu nproc=%d\n",
         tag, s->uptime, s->freepages, s->nproc);
}

int
main(void)
{
  struct sysinfo a, b, c, d, e, f;

  if (sysinfo(&a) < 0) {
    printf("XO046_SYSINFO_FAIL s0\n");
    exit(1);
  }
  show("s0_start", &a);

  char *p1 = sys_sbrk(32768, 1);
  printf("XO046_S1_GROW addr=%p\n", p1);
  if (sysinfo(&b) < 0) {
    printf("XO046_SYSINFO_FAIL s1\n");
    exit(1);
  }
  show("s1_after_grow", &b);

  char *p2 = sys_sbrk(-32768, 1);
  printf("XO046_S1_SHRINK addr=%p\n", p2);
  if (sysinfo(&c) < 0) {
    printf("XO046_SYSINFO_FAIL s2\n");
    exit(1);
  }
  show("s1_after_shrink", &c);

  int pid = fork();
  if (pid < 0) {
    printf("XO046_S2_FORK_FAIL\n");
    exit(1);
  }
  if (pid == 0) {
    if (sysinfo(&d) < 0) {
      printf("XO046_SYSINFO_FAIL child\n");
      exit(1);
    }
    show("s2_child", &d);
    exit(0);
  }
  int status = 0;
  int wp = wait(&status);
  printf("XO046_S2_REAP pid=%d exit=%d\n", wp, status >> 8);
  if (sysinfo(&e) < 0) {
    printf("XO046_SYSINFO_FAIL s3\n");
    exit(1);
  }
  show("s2_after_reap", &e);

  int lazy = sysinfo((struct sysinfo *)0x1234);
  printf("XO046_S3_LAZY ret=%d\n", lazy);
  int bad = sysinfo((struct sysinfo *)0x3fffffe000);
  printf("XO046_S3_BAD ret=%d\n", bad);

  pause(15);
  if (sysinfo(&f) < 0) {
    printf("XO046_SYSINFO_FAIL s4\n");
    exit(1);
  }
  show("s4_after_pause", &f);
  printf("XO046_DONE\n");
  exit(0);
}
