#include "kernel/types.h"
#include "kernel/stat.h"
#include "kernel/fcntl.h"
#include "kernel/riscv.h"
#include "user/user.h"

#define NV 11

static char *names[NV] = {"prio_uart", "prio_virtio", "prio_unused",
                          "senable", "threshold", "plic_claim",
                          "plic_complete", "devintr_ext", "devintr_virtio",
                          "devintr_uart", "virtio_intr"};

static void
snapshot(char *tag)
{
  uint64 v[NV];
  int i;

  for(i = 0; i < NV; i++)
    v[i] = plicstat(i);
  for(i = 0; i < NV; i++)
    printf("XO028_CNT tag=%s id=%d name=%s value=%lu\n", tag, i,
           names[i], v[i]);
}

int
main(void)
{
  char buf[32];
  int fd, n;

  snapshot("before");
  printf("XO028_RUN\n");
  fd = open("xo028tmp", O_CREATE | O_RDWR);
  if(fd < 0){
    printf("XO028_OPEN_FAILED\n");
    exit(1);
  }
  if(write(fd, "xo028 plic virtio block io\n", 27) != 27){
    printf("XO028_WRITE_FAILED\n");
    exit(1);
  }
  close(fd);
  fd = open("xo028tmp", O_RDONLY);
  if(fd < 0){
    printf("XO028_REOPEN_FAILED\n");
    exit(1);
  }
  n = read(fd, buf, sizeof(buf));
  close(fd);
  printf("XO028_FILE n=%d\n", n);
  unlink("xo028tmp");
  snapshot("after");
  printf("XO028_DONE\n");
  exit(0);
}
