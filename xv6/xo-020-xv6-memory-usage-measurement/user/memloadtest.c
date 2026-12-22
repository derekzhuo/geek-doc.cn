#include "kernel/param.h"
#include "kernel/types.h"
#include "user/user.h"

#define PGSIZE 4096
#define HEAP_PAGES 32
#define PIPE_R 0
#define PIPE_W 1
#define MAX_CHILDREN NPROC

struct memstat_snapshot {
  uint64 end_addr;
  uint64 phystop;
  uint64 boot_free;
  uint64 free;
  uint64 nproc;
  uint64 user_pages;
  uint64 sz;
};

static int pfd[2];
static int children[MAX_CHILDREN];
static int nchildren = 0;
static uint64 boot_free_seen = 0;

static void
snapshot(struct memstat_snapshot *st)
{
  if (memstat((uint64)st) < 0) {
    printf("XO020 ERROR memstat failed\n");
    exit(1);
  }
  if (boot_free_seen == 0)
    boot_free_seen = st->boot_free;
}

static void
print_row(const char *tag, int level, struct memstat_snapshot *st)
{
  printf("XO020 %s level=%d free=%lu allocated=%lu nproc=%lu user_pages=%lu sz=%lu\n",
         tag, level, st->free, st->boot_free - st->free,
         st->nproc, st->user_pages, st->sz);
}

static void
spawn_child(void)
{
  int pid = fork();
  char c;

  if (pid < 0)
    return;
  if (pid == 0) {
    close(pfd[PIPE_W]);
    read(pfd[PIPE_R], &c, 1);
    exit(0);
  }
  children[nchildren++] = pid;
}

int
main(void)
{
  struct memstat_snapshot st;
  int targets[] = {0, 4, 8, 16, 32};
  int tiers[] = {0, 1, 2, 4, 8};
  int milestones[] = {16, 32, 48};
  int have, want, i, status;
  uint64 fork_base_free;
  uint64 free_after_wait;

  snapshot(&st);
  printf("XO020 BOOT end=0x%lx phystop=0x%lx boot_free=%lu\n",
         st.end_addr, st.phystop, st.boot_free);
  print_row("BASE", 0, &st);

  // Phase 1: grow one process's eagerly allocated heap and touch each new page.
  have = 0;
  for (i = 0; i < 5; i++) {
    want = targets[i];
    while (have < want) {
      char *p = sbrk(PGSIZE);
      if (p == SBRK_ERROR) {
        printf("XO020 ERROR sbrk failed at %d\n", want);
        exit(1);
      }
      p[0] = (char)(have + 1);
      have++;
    }
    snapshot(&st);
    print_row("HEAP", want, &st);
  }

  // Children block on the pipe so they stay alive through every measurement.
  if (pipe(pfd) < 0) {
    printf("XO020 ERROR pipe failed\n");
    exit(1);
  }
  snapshot(&st);
  fork_base_free = st.free;
  print_row("FORKBASE", 0, &st);

  // Phase 2: fork tiers; each child inherits and eagerly copies 32 heap pages.
  for (i = 0; i < 5; i++) {
    want = tiers[i];
    while (nchildren < want)
      spawn_child();
    snapshot(&st);
    print_row("TIER", want, &st);
  }

  // Phase 3: keep forking until the process table (NPROC) is full.
  for (i = 0; i < 3; i++) {
    want = milestones[i];
    while (nchildren < want) {
      int before = nchildren;
      spawn_child();
      if (nchildren == before)
        break;
    }
    snapshot(&st);
    print_row("LIMIT", want, &st);
  }
  while (nchildren < MAX_CHILDREN) {
    int before = nchildren;
    spawn_child();
    if (nchildren == before)
      break;
  }
  snapshot(&st);
  printf("XO020 LIMIT_STOP children=%d free=%lu allocated=%lu nproc=%lu fork_rc=-1\n",
         nchildren, st.free, st.boot_free - st.free, st.nproc);

  // Phase 4: release every child and check that the physical page ledger closes.
  close(pfd[PIPE_W]);
  for (i = 0; i < nchildren; i++)
    wait(&status);
  close(pfd[PIPE_R]);
  snapshot(&st);
  free_after_wait = st.free;
  printf("XO020 RECOVER free=%lu expected=%lu delta=%ld nproc=%lu\n",
         free_after_wait, fork_base_free,
         (long)(free_after_wait - fork_base_free), st.nproc);
  printf("XO020 ALL_PHASES_DONE\n");
  exit(0);
}
