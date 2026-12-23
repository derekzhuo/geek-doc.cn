#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

// 4 counters from SYS_forkstat:
// 0 calls, 1 uvmcopy_pages, 2 filedup, 3 fail.
static void
snap(const char *name)
{
  uint v[4];
  if (forkstat(v) < 0) {
    printf("XO038_SNAP_FAIL %s\n", name);
    exit(1);
  }
  printf("XO038_SNAP %s", name);
  for (int i = 0; i < 4; i++)
    printf(" %u", v[i]);
  printf("\n");
}

int
main(void)
{
  int sizes[4] = {1, 8, 32, 64};
  snap("s0_start");
  for (int k = 0; k < 4; k++) {
    int n = sizes[k];
    char tag_grown[16], tag_forked[16], tag_shrunk[16];
    tag_grown[0] = 's'; tag_grown[1] = '0' + k; tag_grown[2] = '_';
    tag_grown[3] = 'g'; tag_grown[4] = 0;
    tag_forked[0] = 's'; tag_forked[1] = '0' + k; tag_forked[2] = '_';
    tag_forked[3] = 'f'; tag_forked[4] = 0;
    tag_shrunk[0] = 's'; tag_shrunk[1] = '0' + k; tag_shrunk[2] = '_';
    tag_shrunk[3] = 'r'; tag_shrunk[4] = 0;

    printf("XO038_SIZE k=%d pages=%d\n", k, n);
    sys_sbrk(4096 * n, 1);
    snap(tag_grown);
    int pid = fork();
    if (pid < 0) {
      printf("XO038_FORK_FAIL k=%d\n", k);
      exit(1);
    }
    if (pid == 0)
      exit(0);
    int status = 0;
    int wp = wait(&status);
    printf("XO038_REAP k=%d pid=%d exit=%d\n", k, wp, status >> 8);
    snap(tag_forked);
    sys_sbrk(-4096 * n, 1);
    snap(tag_shrunk);
  }
  printf("XO038_DONE\n");
  exit(0);
}
