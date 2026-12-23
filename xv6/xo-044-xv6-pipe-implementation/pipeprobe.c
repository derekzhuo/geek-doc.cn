#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

#define NSTATS 13

static const char *names[NSTATS] = {
  "alloc", "free",
  "write_calls", "write_bytes", "write_sleeps", "write_wakeups",
  "read_calls", "read_bytes", "read_sleeps", "read_wakeups",
  "close_write", "close_read", "last_close",
};

static void
snap(const char *tag)
{
  uint v[NSTATS];
  if (pipestat(v) < 0) {
    printf("XO044_PIPESTAT_FAIL\n");
    exit(1);
  }
  printf("XO044_SNAP %s", tag);
  for (int i = 0; i < NSTATS; i++)
    printf(" %s=%u", names[i], v[i]);
  printf("\n");
}

int
main(void)
{
  int p[2];
  char buf[512];

  // S1: one small write + one read, no blocking.
  if (pipe(p) < 0) { printf("XO044_PIPE_FAIL s1\n"); exit(1); }
  int w = write(p[1], "abcd", 4);
  int r = read(p[0], buf, 4);
  buf[4] = 0;
  printf("XO044_S1 w=%d r=%d data=%s\n", w, r, buf);
  close(p[0]);
  close(p[1]);
  snap("s1_after");

  // S2: fill the 512-byte ring, block a child writer, drain to wake it.
  if (pipe(p) < 0) { printf("XO044_PIPE_FAIL s2\n"); exit(1); }
  for (int i = 0; i < 512; i++)
    buf[i] = 'A' + (i % 16);
  w = write(p[1], buf, 512);
  printf("XO044_S2_FILL w=%d\n", w);
  snap("s2_filled");

  int pid = fork();
  if (pid < 0) { printf("XO044_FORK_FAIL\n"); exit(1); }
  if (pid == 0) {
    close(p[0]);
    int cw = write(p[1], "XYZW", 4);
    printf("XO044_S2_CHILD w=%d\n", cw);
    close(p[1]);
    exit(0);
  }
  pause(30);                 /* let the child reach sleep_prepare(&pi->nwrite) */
  snap("s2_child_blocked");
  r = read(p[0], buf, 16);
  buf[16] = 0;
  printf("XO044_S2_DRAIN16 r=%d data=%s\n", r, buf);
  pause(30);                 /* let the child finish its 4-byte write */
  snap("s2_after_wake");
  r = read(p[0], buf, 512);
  printf("XO044_S2_DRAIN_REST r=%d\n", r);
  int status = 0;
  wait(&status);
  close(p[0]);
  close(p[1]);
  snap("s2_done");

  // S3: reader closes first; writer gets -1 and zero bytes are copied.
  if (pipe(p) < 0) { printf("XO044_PIPE_FAIL s3\n"); exit(1); }
  close(p[0]);
  w = write(p[1], "ZZ", 2);
  printf("XO044_S3_WRITER w=%d\n", w);
  close(p[1]);
  snap("s3_reader_closed");

  // S4: writer closes first; reader sees EOF (0) without sleeping.
  if (pipe(p) < 0) { printf("XO044_PIPE_FAIL s4\n"); exit(1); }
  close(p[1]);
  r = read(p[0], buf, 16);
  printf("XO044_S4_EOF r=%d\n", r);
  close(p[0]);
  snap("s4_writer_closed");

  printf("XO044_DONE\n");
  exit(0);
}
