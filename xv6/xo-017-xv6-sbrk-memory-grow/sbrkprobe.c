// XO017 probe: drive sbrk()/sbrklazy() across page boundaries, print the
// kernel's read-only counters (SYS_sbrkstat) and raw PTEs (SYS_sbrkpt).
#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"
#include "kernel/vm.h"

static uint64 st[32];
static uint64 pt[64];

static uint64
read_stat(void)
{
  if (sbrkstat(st, 32) != 30) {
    printf("XO017_ERR sbrkstat\n");
    exit(1);
  }
  return st[21];
}

static void
print_counts(void)
{
  printf("  C1 c=%u e=%u l=%u s=%u z=%u fail=%u lw=%u ll=%u g=%u gl=%u ga=%u\n",
         (uint32)st[0], (uint32)st[1], (uint32)st[2], (uint32)st[3],
         (uint32)st[4], (uint32)st[5], (uint32)st[6], (uint32)st[7],
         (uint32)st[8], (uint32)st[9], (uint32)st[10]);
  printf("  C2 uv=%u pa=%u kf=%u mf=%u rbp=%u dc=%u dn=%u dp=%u fp=%u ff=%u\n",
         (uint32)st[11], (uint32)st[12], (uint32)st[13], (uint32)st[14],
         (uint32)st[15], (uint32)st[16], (uint32)st[17], (uint32)st[18],
         (uint32)st[19], (uint32)st[20]);
  printf("  L n=%d t=%d old=0x%x new=0x%x pages=%u freed=%u fva=0x%x\n",
         (int)st[22], (int)st[23], (uint32)st[25], (uint32)st[26],
         (uint32)st[27], (uint32)st[28], (uint32)st[29]);
}

static void
frame(const char *tag, const char *op, char *r, int failed, uint64 old)
{
  uint64 sz = read_stat();
  printf("XO017_FRAME %s %s ret=", tag, op);
  if (failed || r == (char *)-1)
    printf("-1");
  else
    printf("0x%x", (uint32)(uint64)r);
  printf(" sz=0x%x->0x%x\n", (uint32)old, (uint32)sz);
  print_counts();
}

static void
touch_frame(const char *tag, const char *op, uint64 old)
{
  uint64 sz = read_stat();
  printf("XO017_FRAME %s %s sz=0x%x->0x%x\n", tag, op, (uint32)old, (uint32)sz);
  print_counts();
}

static void
dump_pt(uint64 va, int n)
{
  int i, r;
  r = sbrkpt(va, n, pt);
  if (r != n) {
    printf("XO017_ERR sbrkpt %d\n", r);
    exit(1);
  }
  for (i = 0; i < n; i++) {
    uint64 pte = pt[i];
    if (pte == 0) {
      printf("  PT 0x%x pte=0\n", (uint32)(va + (uint64)i * 4096));
    } else {
      uint64 fl = pte & 0x3ff;
      printf("  PT 0x%x pte=0x%lx ppn=0x%lx V=%d R=%d W=%d X=%d U=%d A=%d D=%d\n",
             (uint32)(va + (uint64)i * 4096), pte, pte >> 10,
             (int)(fl & 1), (int)((fl >> 1) & 1), (int)((fl >> 2) & 1),
             (int)((fl >> 3) & 1), (int)((fl >> 4) & 1),
             (int)((fl >> 6) & 1), (int)((fl >> 7) & 1));
    }
  }
}

int
main(void)
{
  char *r;
  char *base;
  uint64 B, big;

  base = sbrk(0);
  B = (uint64)base;
  printf("XO017_BEGIN base=0x%x pid=%d\n", (uint32)B, getpid());

  frame("F0", "sbrk(0)", base, 0, B);
  dump_pt(B, 4);

  r = sbrk(4096);
  frame("F1", "sbrk(+4096)", r, 0, B);
  dump_pt(B, 3);

  r = sbrk(100);
  frame("F2", "sbrk(+100)", r, 0, B + 4096);
  dump_pt(B, 3);

  r = sbrk(100);
  frame("F3", "sbrk(+100)", r, 0, B + 4096 + 100);
  dump_pt(B, 3);

  r = sbrk(0);
  frame("F4", "sbrk(0)", r, 0, B + 4296);

  r = sbrk(-100);
  frame("F5", "sbrk(-100)", r, 0, B + 4296);

  r = sbrk(-4096);
  frame("F6", "sbrk(-4096)", r, 0, B + 4196);
  dump_pt(B, 3);

  r = sbrk(-100);
  frame("F7", "sbrk(-100)", r, 0, B + 100);
  dump_pt(B, 3);

  r = sbrk(-1);
  frame("F8", "sbrk(-1)", r, 0, B);

  r = sbrk(1);
  frame("F9", "sbrk(+1)", r, 0, B - 1);

  r = sbrklazy(8192);
  frame("F10", "sbrklazy(+8192)", r, 0, B);
  dump_pt(B, 3);

  *(volatile char *)(B) = 1;
  *(volatile char *)(B + 4096) = 2;
  touch_frame("F11", "touch B,B+4096", B + 8192);
  dump_pt(B, 3);

  r = sbrk(-4096);
  frame("F12", "sbrk(-4096)", r, 0, B + 8192);
  dump_pt(B, 3);

  big = 64UL * 1024 * 1024;
  r = sbrk((int)big);
  frame("F13", "sbrk(+64MiB)", r, 0, B + 4096);
  *(volatile char *)(B + 4096 + big - 1) = 7;
  printf("XO017_TAILWRITE addr=0x%x ok\n", (uint32)(B + 4096 + big - 1));
  dump_pt(B + 4096 + big - 4096, 1);

  r = sbrk(120 * 1024 * 1024);
  frame("F14", "sbrk(+120MiB)", r, 1, B + 4096 + big);
  dump_pt(B, 3);
  dump_pt(B + 4096 + big - 4096, 1);

  r = sbrk(-(int)big);
  frame("F15", "sbrk(-64MiB)", r, 0, B + 4096 + big);
  dump_pt(B, 3);

  r = sbrk(-4096);
  frame("F16", "sbrk(-4096)", r, 0, B + 4096);
  dump_pt(B, 4);

  printf("XO017_DONE\n");
  exit(0);
}
