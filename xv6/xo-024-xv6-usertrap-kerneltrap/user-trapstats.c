#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

#define NCNT 16

static const char *names[NCNT] = {
  "ut_ecall",
  "ut_ecall_killed",
  "ut_dev1",
  "ut_dev2",
  "ut_vmfault",
  "ut_unexpected",
  "ut_kill",
  "kt_dev1",
  "kt_dev2",
  "kt_yield",
  "kt_timer_noproc",
  "kt_unknown",
  "dev_uart_irq",
  "dev_virtio_irq",
  "dev_other_irq",
  "reserved"
};

static int
appstr(char *buf, int n, const char *s)
{
  while (*s && n < 250)
    buf[n++] = *s++;
  return n;
}

static int
appnum(char *buf, int n, uint64 v)
{
  char t[24];
  int k = 0;

  if (v == 0) {
    buf[n++] = '0';
    return n;
  }
  while (v > 0 && k < 20) {
    t[k++] = '0' + (v % 10);
    v /= 10;
  }
  while (k > 0 && n < 250)
    buf[n++] = t[--k];
  return n;
}

static void
snapshot(const char *tag)
{
  char buf[275];
  int i, n;

  for (i = 0; i < NCNT; i++) {
    n = 0;
    n = appstr(buf, n, "XO024_CNT tag=");
    n = appstr(buf, n, tag);
    n = appstr(buf, n, " id=");
    n = appnum(buf, n, i);
    n = appstr(buf, n, " name=");
    n = appstr(buf, n, names[i]);
    n = appstr(buf, n, " value=");
    n = appnum(buf, n, trapcnt(i));
    buf[n++] = '\n';
    write(1, buf, n);
  }
}

int
main(void)
{
  char *p;
  volatile uint64 i;
  uint64 addr;
  int ok = 0;

  printf("XO024_TRAPSTATS pid=%d\n", getpid());
  snapshot("pre");

  printf("XO024_SPIN_BEGIN\n");
  for (i = 0; i < 500000000UL; i++)
    ;
  printf("XO024_SPIN_END\n");

  snapshot("postspin");

  p = sbrklazy(4096);
  if (p == SBRK_ERROR) {
    printf("XO024_LAZY sbrklazy failed\n");
    exit(1);
  }
  addr = (uint64)p;
  p[0] = 'L';
  p[4095] = 'Z';
  if (p[0] == 'L' && p[4095] == 'Z')
    ok = 1;
  printf("XO024_LAZY addr=0x%lx ok=%d\n", addr, ok);

  snapshot("post");

  printf("XO024_DONE\n");
  exit(0);
}
