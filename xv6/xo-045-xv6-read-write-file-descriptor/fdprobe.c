#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

#define NSTATS 12

static const char *names[NSTATS] = {
  "filealloc", "filedup", "close_dec", "close_last",
  "fdalloc", "bad_fd", "read_calls", "read_bytes",
  "write_calls", "write_bytes", "ofile_used", "refsum",
};

static void
snap(const char *tag)
{
  uint v[NSTATS];
  if (fdstat(v) < 0) {
    printf("XO045_FDSTAT_FAIL\n");
    exit(1);
  }
  printf("XO045_SNAP %s", tag);
  for (int i = 0; i < NSTATS; i++)
    printf(" %s=%u", names[i], v[i]);
  printf("\n");
}

int
main(void)
{
  int fd, fd2, p[2], status = 0;
  char buf[32];

  snap("s0_start");

  // S1: open -> dup -> read through both fds (shared offset) -> staged closes.
  fd = open("README", 0);
  if (fd < 0) { printf("XO045_OPEN_FAIL\n"); exit(1); }
  fd2 = dup(fd);
  printf("XO045_S1_FDS fd=%d fd2=%d\n", fd, fd2);
  int r1 = read(fd, buf, 16); buf[16] = 0;
  printf("XO045_S1_READ1 r=%d data=%s\n", r1, buf);
  int r2 = read(fd2, buf, 16); buf[16] = 0;
  printf("XO045_S1_READ2 r=%d data=%s\n", r2, buf);
  close(fd);
  int r3 = read(fd2, buf, 8); buf[8] = 0;
  printf("XO045_S1_READ3 r=%d data=%s\n", r3, buf);
  close(fd2);
  snap("s1_after");

  // S2: fork shares struct file; child close only decrements f->ref.
  fd = open("README", 0);
  if (fd < 0) { printf("XO045_OPEN_FAIL\n"); exit(1); }
  int pid = fork();
  if (pid < 0) { printf("XO045_FORK_FAIL\n"); exit(1); }
  if (pid == 0) {
    close(fd);
    exit(0);
  }
  pause(20);
  wait(&status);
  snap("s2_child_closed");
  int r4 = read(fd, buf, 4); buf[4] = 0;
  printf("XO045_S2_READ r=%d data=%s\n", r4, buf);
  close(fd);
  snap("s2_parent_closed");

  // S3: four operations on an already closed fd must all fail with bad_fd++.
  int a = read(fd, buf, 4);
  int b = write(fd, "x", 1);
  int c = dup(fd);
  int d = close(fd);
  printf("XO045_S3_BAD read=%d write=%d dup=%d close=%d\n", a, b, c, d);
  snap("s3_bad_fd");

  // S4: pipe fds are ordinary struct file objects with readable/writable flags.
  if (pipe(p) < 0) { printf("XO045_PIPE_FAIL\n"); exit(1); }
  int w = write(p[1], "OK", 2);
  int r5 = read(p[0], buf, 2); buf[2] = 0;
  printf("XO045_S4_PIPE w=%d r=%d data=%s\n", w, r5, buf);
  close(p[0]);
  close(p[1]);
  snap("s4_pipe_done");

  printf("XO045_DONE\n");
  exit(0);
}
