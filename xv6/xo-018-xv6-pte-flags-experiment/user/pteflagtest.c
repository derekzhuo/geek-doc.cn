//
// Exercise PTE_U / PTE_W / PTE_V clearing on a mapped user page.
// Each scenario runs in its own child so a killed child cannot stop the run.
//

#include "kernel/param.h"
#include "kernel/types.h"
#include "user/user.h"

#define PGSIZE 4096
#define OP_U 1
#define OP_W 2
#define OP_V 3
#define MAGIC 0x5a5a5a5a5a5a5a5aULL
#define REWRITE 0x1111111111111111ULL

struct scenario {
  char *name;
  int op;
  int store;
};

static struct scenario cases[] = {
  {"baseline",      0,    0},
  {"clear-U-load",  OP_U, 0},
  {"clear-W-store", OP_W, 1},
  {"clear-V-load",  OP_V, 0},
  {"clear-U-store", OP_U, 1},
};

int
main(void)
{
  int i, status;

  for (i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
    struct scenario *c = &cases[i];
    int pid;
    printf("XO018 BEGIN name=%s\n", c->name);
    pid = fork();
    if (pid < 0) {
      printf("XO018 FORK_FAIL name=%s\n", c->name);
      exit(1);
    }
    if (pid == 0) {
      char *base = sbrk(PGSIZE);
      uint64 va = (uint64)base;
      uint64 before, after;
      int rc;

      if (base == SBRK_ERROR) {
        printf("XO018 SCENARIO=%s STEP=sbrk RESULT=FAIL\n", c->name);
        exit(2);
      }
      *(uint64 *)base = MAGIC;
      before = *(uint64 *)base;
      printf("XO018 SCENARIO=%s STEP=base va=0x%lx before=0x%lx\n",
             c->name, va, before);

      if (c->op != 0) {
        rc = pteflag(va, c->op);
        printf("XO018 SCENARIO=%s STEP=clear op=%d rc=%d\n",
               c->name, c->op, rc);
        if (rc != 0)
          exit(3);
      }

      if (c->store)
        *(uint64 *)base = REWRITE;
      after = *(uint64 *)base;
      printf("XO018 SCENARIO=%s STEP=access kind=%s after=0x%lx\n",
             c->name, c->store ? "store+load" : "load", after);
      exit(0);
    }

    pid = wait(&status);
    printf("XO018 PARENT name=%s child=%d status=%d\n", c->name, pid, status);
  }

  printf("XO018 ALL_SCENARIOS_DONE\n");
  exit(0);
}
