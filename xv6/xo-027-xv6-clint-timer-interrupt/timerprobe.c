#include "kernel/types.h"
#include "kernel/stat.h"
#include "kernel/riscv.h"
#include "user/user.h"

#define NV 6
static char *names[NV] = {"clockintr", "devintr_timer", "ut_timer",
                          "kt_timer", "yield", "ticks"};

static void
snapshot(char *tag)
{
  uint64 v[NV];
  int i;

  for(i = 0; i < NV; i++)
    v[i] = tickcnt(i);
  for(i = 0; i < NV; i++)
    printf("XO027_CNT tag=%s id=%d name=%s value=%lu\n", tag, i,
           names[i], v[i]);
}

int
main(int argc, char **argv)
{
  int n = 20;

  if(argc > 1){
    int k = 0;
    char *s = argv[1];
    while(*s >= '0' && *s <= '9'){
      k = k * 10 + (*s - '0');
      s++;
    }
    if(k > 0)
      n = k;
  }
  snapshot("before");
  printf("XO027_RUN pause_ticks=%d\n", n);

  int pid1 = fork();
  if(pid1 == 0){
    volatile uint64 x = 0;
    for(;;)
      x++;
    exit(0);
  }
  int pid2 = fork();
  if(pid2 == 0){
    volatile uint64 x = 0;
    for(;;)
      x++;
    exit(0);
  }
  pause(n);
  kill(pid1);
  kill(pid2);
  wait(0);
  wait(0);
  snapshot("after");
  printf("XO027_DONE\n");
  exit(0);
}
