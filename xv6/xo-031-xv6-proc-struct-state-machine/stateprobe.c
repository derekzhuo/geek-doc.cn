#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

#define PSTRACE_RESET 100
#define PSTRACE_COUNT 200
#define PSTRACE_DUMP  201
#define PSTRACE_MAX   128
#define NSTATES       6

struct pstate_event {
  int seq;
  int pid;
  int old;
  int new;
};

static const char *names[NSTATES] = {
  "UNUSED", "USED", "SLEEPING", "RUNNABLE", "RUNNING", "ZOMBIE"
};

static void
fail(char *msg)
{
  printf("XO031_FAIL %s\n", msg);
  exit(1);
}

static const char *
sname(int s)
{
  if(s >= 0 && s < NSTATES)
    return names[s];
  return "?";
}

int
main(void)
{
  int dp[2], rp[2], st, n, i, child, seen;
  char c;
  static struct pstate_event ev[PSTRACE_MAX];

  if(pipe(dp) < 0 || pipe(rp) < 0)
    fail("pipe");
  if(statetrace(PSTRACE_RESET, 0) < 0)
    fail("statetrace_reset");

  child = fork();
  if(child < 0)
    fail("fork");

  if(child == 0){
    close(dp[1]);
    close(rp[0]);
    if(write(rp[1], "R", 1) != 1)
      exit(2);
    if(read(dp[0], &c, 1) != 1)
      exit(3);
    close(dp[0]);
    close(rp[1]);
    exit(7);
  }

  close(dp[0]);
  close(rp[1]);
  if(read(rp[0], &c, 1) != 1)
    fail("ready_read");
  pause(20);
  if(write(dp[1], "G", 1) != 1)
    fail("wake_write");

  st = 0;
  if(wait(&st) != child)
    fail("wait_pid");
  pause(5);

  n = statetrace(PSTRACE_COUNT, 0);
  if(n < 0)
    fail("count");
  if(n > PSTRACE_MAX)
    n = PSTRACE_MAX;
  if(n > 0 && statetrace(PSTRACE_DUMP, (uint64)ev) != n)
    fail("dump");

  printf("XO031_TRACE n=%d child=%d waitstatus=%d\n", n, child, st);
  seen = 0;
  for(i = 0; i < n; i++){
    if(ev[i].pid == child){
      seen++;
      printf("XO031_EVT seq=%d child=%d %s->%s\n",
             ev[i].seq, ev[i].pid, sname(ev[i].old), sname(ev[i].new));
    }
  }
  printf("XO031_DONE child_events=%d\n", seen);
  exit(0);
}
