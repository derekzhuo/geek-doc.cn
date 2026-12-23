// costprobe: measure ecall, timer interrupt, and UART device interrupt
// trap costs with rdcycle on xv6-riscv (fixed commit fa2ddcb7ca87).
//
// Kernel patch (xv6-trapcost.patch) adds SYS_trapcost (23):
//   op 100      reset all 32 cycle counters
//   op 200      copy all 32 counter words into the user buffer atomically
//   op 0..31    read one counter word
// Groups: 0 ecall usertrap, 4 timer usertrap, 8 timer kerneltrap,
//         12 device usertrap, 16 device kerneltrap,
//         20 uartintr body, 24 virtio_disk_intr body, 28 clockintr body.
// Each group is {count, sum, min, max}.

#include "kernel/types.h"
#include "kernel/stat.h"
#include "user/user.h"

#define N_ECALL 20000
#define SPIN_TIME 30000000ULL  // about 3 s at the 10 MHz timebase
#define DRAIN_TIME 5000000ULL  // 0.5 s: let UART TX from printf finish

static uint64 snap[32];

static inline uint64
rdcycle(void)
{
  uint64 x;
  asm volatile("rdcycle %0" : "=r"(x));
  return x;
}

static inline uint64
rdtime(void)
{
  uint64 x;
  asm volatile("rdtime %0" : "=r"(x));
  return x;
}

static void
spin_until(uint64 deadline)
{
  while (rdtime() < deadline)
    ;
}

static void
stats_reset(void)
{
  trapcost(100, 0);
}

static void
stats_snap(void)
{
  trapcost(200, (uint64)snap);
}

int
main(void)
{
  uint64 sum, mn, mx, d, a, b;
  int bad = 0;

  printf("XO030_META pid=%d\n", getpid());

  // Phase A1: back-to-back rdcycle pair baseline.
  sum = 0;
  mn = ~0ULL;
  mx = 0;
  for (int i = 0; i < N_ECALL; i++) {
    a = rdcycle();
    b = rdcycle();
    d = b - a;
    sum += d;
    if (d < mn)
      mn = d;
    if (d > mx)
      mx = d;
  }
  printf("XO030_BASE n=%d sum=0x%lx min=%lx max=%lx\n", N_ECALL, sum, mn, mx);

  // Phase A2: N_ECALL getpid() round trips measured in user mode,
  // plus kernel-side usertrap span (entry -> just before return satp).
  stats_reset();
  sum = 0;
  mn = ~0ULL;
  mx = 0;
  for (int i = 0; i < N_ECALL; i++) {
    a = rdcycle();
    int p = getpid();
    b = rdcycle();
    d = b - a;
    if (p <= 0)
      bad++;
    sum += d;
    if (d < mn)
      mn = d;
    if (d > mx)
      mx = d;
  }
  stats_snap();
  printf("XO030_ECALL n=%d bad=%d user_sum=0x%lx user_min=%lx user_max=%lx "
         "k_count=%lx k_sum=0x%lx k_min=%lx k_max=%lx\n",
         N_ECALL, bad, sum, mn, mx, snap[0], snap[1], snap[2], snap[3]);

  // Phase B: timer interrupts while spinning in user mode (no syscalls).
  printf("XO030_TIMER_ARM\n");
  spin_until(rdtime() + DRAIN_TIME);
  stats_reset();
  int tick0 = uptime();
  spin_until(rdtime() + SPIN_TIME);
  int tick1 = uptime();
  stats_snap();
  printf("XO030_TIMER ticks=%d ut_count=%lx ut_sum=0x%lx ut_min=%lx ut_max=%lx "
         "kt_count=%lx kt_sum=0x%lx kt_min=%lx kt_max=%lx "
         "clock_count=%lx clock_sum=0x%lx clock_min=%lx clock_max=%lx\n",
         tick1 - tick0, snap[4], snap[5], snap[6], snap[7],
         snap[8], snap[9], snap[10], snap[11],
         snap[28], snap[29], snap[30], snap[31]);

  // Phase C: UART receive/echo interrupts while spinning in user mode.
  // The driver sends 16 letters + newline after seeing XO030_UART_READY.
  printf("XO030_UART_READY\n");
  spin_until(rdtime() + DRAIN_TIME);
  stats_reset();
  spin_until(rdtime() + SPIN_TIME);
  stats_snap();
  // Consume the buffered input line (16 letters + newline) so the shell
  // does not see it as a command after costprobe exits.
  {
    char buf[32];
    int got = 0;
    while (got < 32) {
      int n = read(0, buf + got, 1);
      if (n <= 0)
        break;
      got += n;
      if (buf[got - 1] == '\n')
        break;
    }
    printf("\nXO030_DEV got=%d ut_count=%lx ut_sum=0x%lx ut_min=%lx ut_max=%lx "
           "kt_count=%lx kt_sum=0x%lx kt_min=%lx kt_max=%lx "
           "uart_count=%lx uart_sum=0x%lx uart_min=%lx uart_max=%lx "
           "virtio_count=%lx virtio_sum=0x%lx virtio_min=%lx virtio_max=%lx\n",
           got, snap[12], snap[13], snap[14], snap[15], snap[16], snap[17],
           snap[18], snap[19], snap[20], snap[21], snap[22], snap[23],
           snap[24], snap[25], snap[26], snap[27]);
  }

  printf("XO030_DONE bad=%d\n", bad);
  exit(0);
}
