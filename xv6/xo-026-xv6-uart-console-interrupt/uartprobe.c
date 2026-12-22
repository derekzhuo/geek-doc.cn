#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

#define NCNT 12

static const char *names[NCNT] = {
  "plic_claim",
  "plic_complete",
  "devintr_uart",
  "uartintr",
  "uartintr_txwake",
  "uartintr_rx",
  "consoleintr",
  "console_stored",
  "console_wakeup",
  "consoleread_sleep",
  "consoleread_wake",
  "consoleread_ret"
};

static void
snapshot(const char *tag)
{
  uint64 v[NCNT];
  int i;

  for (i = 0; i < NCNT; i++)
    v[i] = uartcnt(i);
  for (i = 0; i < NCNT; i++)
    printf("XO026_CNT tag=%s id=%d name=%s value=%lu\n", tag, i, names[i], v[i]);
}

static void
printhex(char *buf, int n)
{
  static const char hexd[] = "0123456789abcdef";
  char h[2];
  int i;

  for (i = 0; i < n && i < 32; i++) {
    h[0] = hexd[(buf[i] >> 4) & 0xf];
    h[1] = hexd[buf[i] & 0xf];
    write(1, h, 2);
  }
}

int
main(void)
{
  int p[2], pid, n, got, r;
  char buf[32];

  printf("XO026_PROBE pid=%d\n", getpid());
  snapshot("before");

  if (pipe(p) < 0) {
    printf("XO026_PIPE_FAIL\n");
    exit(1);
  }
  pid = fork();
  if (pid < 0) {
    printf("XO026_FORK_FAIL\n");
    exit(1);
  }
  if (pid == 0) {
    close(p[0]);
    n = read(0, buf, sizeof(buf));
    write(p[1], &n, sizeof(n));
    if (n > 0)
      write(p[1], buf, n);
    close(p[1]);
    exit(0);
  }

  close(p[1]);
  pause(20);
  printf("XO026_WAIT\n");
  snapshot("wait");

  n = 0;
  if (read(p[0], &n, sizeof(n)) != sizeof(n))
    n = -1;
  got = 0;
  while (n > 0 && got < n) {
    r = read(p[0], buf + got, n - got);
    if (r <= 0)
      break;
    got += r;
  }
  close(p[0]);
  wait(0);

  printf("XO026_READ n=%d hex=", n);
  if (n > 0)
    printhex(buf, n);
  printf("\n");

  snapshot("after");
  printf("XO026_DONE\n");
  exit(0);
}
