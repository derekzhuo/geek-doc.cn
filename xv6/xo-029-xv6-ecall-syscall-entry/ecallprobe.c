#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"
#include "kernel/fcntl.h"

int
main(void)
{
  int pid = getpid();
  int n = write(1, "XO029\n", 6);
  int fd = open("xo029tmp", O_CREATE | O_RDWR);
  if(fd >= 0)
    close(fd);
  unlink("xo029tmp");
  exit(0);
  return pid + n;
}
