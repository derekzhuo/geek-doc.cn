#include "kernel/types.h"
#include "kernel/stat.h"
#include "kernel/elf.h"
#include "kernel/fcntl.h"
#include "user/user.h"

// 29 counters from SYS_execstat:
// 0 call, 1 path_fail, 2 arg_fail, 3 exec, 4 ok, 5 fail,
// 6 nofile, 7 short_hdr, 8 bad_magic, 9 pt_fail, 10 ph_read,
// 11 memsz_lt, 12 overflow, 13 unaligned, 14 seg_alloc, 15 loadseg,
// 16 stack_alloc, 17 arg_space, 18 arg_copyout, 19 bad_total,
// 20 bad_pt_free, 21 bad_kept_old, 22 commit_old_free,
// 23 last_bad_sz, 24 last_bad_pages, 25 last_old_pages,
// 26 last_new_pages, 27 last_argc, 28 cur_sz.
#define NVAL 29
static uint snapv[NVAL];
static char big[4100];
static char chunk[512];

static void
capture(void)
{
  if (execstat(snapv) < 0) {
    printf("XO043_SNAP_FAIL\n");
    exit(1);
  }
}

static void
dump(const char *name)
{
  printf("XO043_SNAP %s", name);
  for (int i = 0; i < NVAL; i++)
    printf(" %u", snapv[i]);
  printf("\n");
}

static int
freadat(const char *path, uint64 off, void *dst, int n)
{
  int fd = open(path, 0);
  if (fd < 0)
    return -1;
  char skip[256];
  uint64 left = off;
  while (left > 0) {
    int c = left > sizeof(skip) ? (int)sizeof(skip) : (int)left;
    if (read(fd, skip, c) != c) {
      close(fd);
      return -1;
    }
    left -= c;
  }
  int got = 0;
  while (got < n) {
    int r = read(fd, (char *)dst + got, n - got);
    if (r <= 0)
      break;
    got += r;
  }
  close(fd);
  return got;
}

static int
truncfile(const char *src, const char *dst, uint64 keep)
{
  int in = open(src, 0);
  if (in < 0)
    return -1;
  int out = open(dst, O_CREATE | O_WRONLY | O_TRUNC);
  if (out < 0) {
    close(in);
    return -1;
  }
  uint64 left = keep;
  int bad = 0;
  while (left > 0) {
    int want = left > sizeof(chunk) ? (int)sizeof(chunk) : (int)left;
    int n = read(in, chunk, want);
    if (n <= 0) {
      bad = 1;
      break;
    }
    if (write(out, chunk, n) != n) {
      bad = 1;
      break;
    }
    left -= n;
  }
  close(in);
  close(out);
  return bad ? -1 : (int)keep;
}

static int
copypatch(const char *src, const char *dst, uint64 off, const char *patch, int plen)
{
  int in = open(src, 0);
  if (in < 0)
    return -1;
  int out = open(dst, O_CREATE | O_WRONLY | O_TRUNC);
  if (out < 0) {
    close(in);
    return -1;
  }
  uint64 pos = 0;
  int bad = 0;
  for (;;) {
    int n = read(in, chunk, sizeof(chunk));
    if (n < 0) {
      bad = 1;
      break;
    }
    if (n == 0)
      break;
    for (int i = 0; i < n; i++) {
      uint64 p = pos + i;
      if (patch && p >= off && p < off + (uint64)plen)
        chunk[i] = patch[p - off];
    }
    if (write(out, chunk, n) != n) {
      bad = 1;
      break;
    }
    pos += n;
  }
  close(in);
  close(out);
  return bad ? -1 : (int)pos;
}

static void
put64(unsigned char *p, uint64 v)
{
  for (int i = 0; i < 8; i++)
    p[i] = (v >> (8 * i)) & 0xff;
}

// Build the malformed ELF copies next to echo on the xv6 filesystem.
static void
craft(void)
{
  struct elfhdr eh;
  struct proghdr ph, load_ph;
  unsigned char patch[32];
  uint64 loadoff = 0;

  int eh_n = freadat("/echo", 0, &eh, sizeof(eh));
  if (eh_n != sizeof(eh)) {
    printf("XO043_CRAFT read elfhdr failed n=%d\n", eh_n);
    exit(1);
  }
  if (eh.magic != ELF_MAGIC) {
    printf("XO043_CRAFT bad echo magic=%x\n", eh.magic);
    exit(1);
  }
  // The first program header of a RISC-V binary is an attributes note,
  // so scan for the first PT_LOAD instead of assuming index 0.
  for (int i = 0; i < eh.phnum; i++) {
    int ph_n = freadat("/echo", eh.phoff + i * sizeof(ph), &ph, sizeof(ph));
    if (ph_n != sizeof(ph)) {
      printf("XO043_CRAFT ph read failed i=%d n=%d\n", i, ph_n);
      exit(1);
    }
    if (ph.type == ELF_PROG_LOAD) {
      if (loadoff == 0) {
        loadoff = eh.phoff + i * sizeof(ph);
        load_ph = ph;
        printf("XO043_CRAFT echo phoff=%d phnum=%d ptload_index=%d memsz=%d filesz=%d vaddr=%d\n",
               (int)eh.phoff, (int)eh.phnum, i, (int)ph.memsz, (int)ph.filesz,
               (int)ph.vaddr);
      }
    }
  }
  if (loadoff == 0) {
    printf("XO043_CRAFT echo has no PT_LOAD\n");
    exit(1);
  }

  // bad magic: first four bytes zeroed.
  unsigned char zero4[4] = {0, 0, 0, 0};
  if (copypatch("/echo", "/bmagic", 0, (char *)zero4, 4) < 0) {
    printf("XO043_CRAFT bmagic failed\n");
    exit(1);
  }
  // short header: only ten bytes on disk.
  if (truncfile("/echo", "/bshort", 10) < 0) {
    printf("XO043_CRAFT bshort failed\n");
    exit(1);
  }
  // memsz < filesz on the first PT_LOAD.
  put64(patch, load_ph.filesz - 1);
  if (copypatch("/echo", "/bmemsz", loadoff + 40, (char *)patch, 8) < 0) {
    printf("XO043_CRAFT bmemsz failed\n");
    exit(1);
  }
  // memsz huge: the checks pass and uvmalloc runs out of physical pages.
  put64(patch, 0xffffffffffffffffULL);
  if (copypatch("/echo", "/bhuge", loadoff + 40, (char *)patch, 8) < 0) {
    printf("XO043_CRAFT bhuge failed\n");
    exit(1);
  }
  // vaddr + memsz wraps around: vaddr=0xfffffffffffff000 filesz=0x1000 memsz=0x2000.
  put64(patch + 0, 0xfffffffffffff000ULL);
  put64(patch + 8, load_ph.paddr);
  put64(patch + 16, 0x1000);
  put64(patch + 24, 0x2000);
  if (copypatch("/echo", "/bover", loadoff + 16, (char *)patch, 32) < 0) {
    printf("XO043_CRAFT bover failed\n");
    exit(1);
  }
  // vaddr not page aligned.
  put64(patch, 1);
  if (copypatch("/echo", "/balign", loadoff + 16, (char *)patch, 8) < 0) {
    printf("XO043_CRAFT balign failed\n");
    exit(1);
  }
  // truncated right after the first PT_LOAD header: headers parse fine,
  // segment bytes are missing.
  if (truncfile("/echo", "/btrunc", loadoff + sizeof(ph)) < 0) {
    printf("XO043_CRAFT btrunc failed\n");
    exit(1);
  }
  printf("XO043_CRAFT bad ELF copies ready\n");
}

// Run one failing exec inside a fresh child and wait for it; the child prints
// the return value and the cur_sz it saw before and after the call.
static void
run_child(const char *tag, const char *path, char **argv, int ret_ok)
{
  int pid = fork();
  if (pid == 0) {
    capture();
    uint before = snapv[28];
    int r = exec(path, argv);
    capture();
    uint after = snapv[28];
    printf("XO043_%s_CHILD ret=%d before_sz=%u after_sz=%u\n", tag, r, before, after);
    exit(ret_ok);
  }
  int st = 0;
  int wp = wait(&st);
  printf("XO043_%s_WAIT pid=%d forkpid=%d status=%d\n", tag, wp, pid, st);
}

int
main(void)
{
  int st, wp;
  int pid;
  char *argv[4];

  craft();
  capture();
  dump("f0_start");

  // F1: namei cannot find the program.
  argv[0] = "nosuch";
  argv[1] = 0;
  run_child("F1", "/nosuch", argv, 0);
  capture();
  dump("f1_nofile");

  // F2: first four bytes are not the ELF magic.
  argv[0] = "bmagic";
  argv[1] = 0;
  run_child("F2", "/bmagic", argv, 0);
  capture();
  dump("f2_badmagic");

  // F3: file shorter than one elfhdr.
  argv[0] = "bshort";
  argv[1] = 0;
  run_child("F3", "/bshort", argv, 0);
  capture();
  dump("f3_shorthdr");

  // F4: memsz < filesz in the first PT_LOAD.
  argv[0] = "bmemsz";
  argv[1] = 0;
  run_child("F4", "/bmemsz", argv, 0);
  capture();
  dump("f4_memszlt");

  // F5: vaddr + memsz wraps around 64 bits.
  argv[0] = "bover";
  argv[1] = 0;
  run_child("F5", "/bover", argv, 0);
  capture();
  dump("f5_overflow");

  // F6: vaddr is not page aligned.
  argv[0] = "balign";
  argv[1] = 0;
  run_child("F6", "/balign", argv, 0);
  capture();
  dump("f6_unaligned");

  // F7: memsz = 0xffffffffffffffff passes every check; uvmalloc runs out of
  // physical pages, frees what it mapped and returns 0.
  argv[0] = "bhuge";
  argv[1] = 0;
  run_child("F7", "/bhuge", argv, 0);
  capture();
  dump("f7_segalloc");

  // F8: header and phdr parse, segment data missing.
  argv[0] = "btrunc";
  argv[1] = 0;
  run_child("F8", "/btrunc", argv, 0);
  capture();
  dump("f8_loadseg");

  // F9: a 4000-byte argument still fits the 1-page stack check (sp ends at
  // 0x3030, 48 bytes above stackbase), so exec commits; the child starts as
  // echo and dies on the guard page in main's prologue.
  memset(big, 'A', 4000 - 1);
  big[4000 - 1] = 0;
  argv[0] = "echo";
  argv[1] = big;
  argv[2] = 0;
  run_child("F9", "/echo", argv, 0);
  capture();
  dump("f9_boundary");

  // F10: 4060 bytes no longer fit: the ustack pointer array drops below
  // stackbase, kexec goes to bad: after the ELF is loaded and the file is
  // already closed (ip == 0), and frees the new page table.
  memset(big, 'B', 4060 - 1);
  big[4060 - 1] = 0;
  argv[0] = "echo";
  argv[1] = big;
  argv[2] = 0;
  run_child("F10", "/echo", argv, 0);
  capture();
  dump("f10_argspace");

  // F11: argv pointer itself is bad: sys_exec fails before kexec.
  argv[0] = "echo";
  argv[1] = 0;
  run_child("F11", "/echo", (char **)0x2, 0);
  capture();
  dump("f11_argfail");

  // F12: a well-formed exec succeeds in a child; echo replaces it and prints.
  pid = fork();
  if (pid == 0) {
    char *okargv[] = {"echo", "XO043_OK", 0};
    exec("/echo", okargv);
    printf("XO043_F12_EXEC_RETURNED\n");
    exit(9);
  }
  st = 0;
  wp = wait(&st);
  printf("XO043_F12_WAIT pid=%d forkpid=%d status=%d\n", wp, pid, st);
  capture();
  dump("f12_ok");

  printf("XO043_DONE\n");
  exit(0);
}
