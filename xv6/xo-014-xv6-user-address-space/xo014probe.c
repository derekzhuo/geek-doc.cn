#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

#define XO014_PAGE 4096

int
main(void)
{
  volatile uint *zero = (volatile uint *)0;
  uint elf_magic = *zero;

  printf("XO014_USER begin pid=%d zero=%x\n", getpid(), elf_magic);

  volatile char *eager = sbrk(3 * XO014_PAGE);
  if (eager == SBRK_ERROR) {
    printf("XO014_USER eager sbrk failed\n");
    exit(1);
  }
  for (int i = 0; i < 3; i++)
    eager[i * XO014_PAGE] = (char)('A' + i);

  volatile char *lazy = sbrklazy(2 * XO014_PAGE);
  if (lazy == SBRK_ERROR) {
    printf("XO014_USER lazy sbrk failed\n");
    exit(1);
  }
  printf("XO014_USER ranges eager=%p lazy=%p\n", eager, lazy);

  lazy[0] = 'X';
  lazy[XO014_PAGE] = 'Y';
  printf("XO014_USER touched lazy pages: %c%c\n", lazy[0], lazy[XO014_PAGE]);

  if (sbrk(-5 * XO014_PAGE) == SBRK_ERROR) {
    printf("XO014_USER shrink failed\n");
    exit(1);
  }
  printf("XO014_USER done\n");
  exit(0);
}
