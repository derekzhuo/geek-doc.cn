#include <stdint.h>
#include "uart.h"
#include "clint.h"

/* finisher word: (exit_code << 16) | status, FINISHER_PASS = 0x5555 */
#define FINISHER_BASE 0x100000u
#define FINISHER_PASS 0x5555u
#define EXIT_CODE 66

/* Virtual-clock ticks at the default 10 MHz ACLINT timebase (30 ms virtual). */
#define TIMER_TICK_DELTA 300000ull

#define MCAUSE_M_SOFT 0x8000000000000003ull
#define MCAUSE_M_TIMER 0x8000000000000007ull
#define MIP_MSIP 0x08u  /* bit 3: machine-level software interrupt pending */
#define MIP_MTIP 0x80u  /* bit 7: machine-level timer interrupt pending   */

static volatile uint32_t timer_traps;
static volatile uint32_t soft_traps;
static volatile uint32_t last_mip;
static volatile uint64_t last_mtime;

static void finisher_exit(void)
{
    *(volatile uint32_t *)FINISHER_BASE =
        ((uint32_t)EXIT_CODE << 16) | FINISHER_PASS;
}

static uint64_t read_csr_mcause(void)
{
    uint64_t v;
    __asm__ volatile("csrr %0, mcause" : "=r"(v));
    return v;
}

static uint64_t read_csr_mip(void)
{
    uint64_t v;
    __asm__ volatile("csrr %0, mip" : "=r"(v));
    return v;
}

void trap_handler(void)
{
    uint64_t cause = read_csr_mcause();
    uint64_t mip = read_csr_mip();
    uint64_t now = clint_mtime();

    last_mip = (uint32_t)mip;
    last_mtime = now;

    if (cause == MCAUSE_M_TIMER) {
        timer_traps++;
        tprintf("TRAP timer #%u mcause=0x%lx mip=0x%x mtime=%lu\n",
                (unsigned int)timer_traps, (unsigned long)cause,
                (unsigned int)mip, (unsigned long)now);
        /* Writing mtimecmp > mtime clears MIP.MTIP and arms the next tick. */
        clint_set_mtimecmp(now + TIMER_TICK_DELTA);
    } else if (cause == MCAUSE_M_SOFT) {
        soft_traps++;
        tprintf("TRAP soft  #%u mcause=0x%lx mip=0x%x mtime=%lu\n",
                (unsigned int)soft_traps, (unsigned long)cause,
                (unsigned int)mip, (unsigned long)now);
        /* MSIP is level-triggered: only a write of 0 clears MIP.MSIP. */
        clint_msip_write(0);
    } else {
        tprintf("GS007_TICK_FAIL unexpected_mcause=0x%lx\n",
                (unsigned long)cause);
        finisher_exit();
    }
}

int main(void)
{
    uint64_t t0, t1, t2;
    volatile uint32_t spin;

    uart_init();
    tprintf("GS007 CLINT tick test on geek_soc64\n");
    tprintf("mtimecmp=0x%x mtime=0x%x msip=0x%x\n",
            CLINT_MTIMECMP, CLINT_MTIME, CLINT_MSIP);

    /* Step 1: mtime must advance on its own. */
    t0 = clint_mtime();
    for (spin = 0; spin < 20000; spin++)
        __asm__ volatile("nop");
    t1 = clint_mtime();
    for (spin = 0; spin < 20000; spin++)
        __asm__ volatile("nop");
    t2 = clint_mtime();
    tprintf("tick t0=%lu t1=%lu t2=%lu delta=%lu\n",
            (unsigned long)t0, (unsigned long)t1, (unsigned long)t2,
            (unsigned long)(t2 - t0));

    if (t2 <= t0) {
        tprintf("GS007_TICK_FAIL mtime_not_advancing t0=%u t2=%u\n",
                (unsigned int)t0, (unsigned int)t2);
        finisher_exit();
        return 0;
    }

    /* Step 2: mtimecmp hit -> MIP.MTIP -> M-mode timer interrupt. */
    clint_set_mtimecmp(t2 + TIMER_TICK_DELTA);
    __asm__ volatile("csrs mstatus, %0" :: "r"(0x8ull));  /* MIE */
    __asm__ volatile("csrs mie, %0" :: "r"(0x80ull));    /* MTIE */

    for (spin = 0; spin < 20000000u && timer_traps < 2; spin++)
        ;
    if (timer_traps < 2) {
        tprintf("GS007_TICK_FAIL timer_irq_missing count=%u\n",
                (unsigned int)timer_traps);
        finisher_exit();
        return 0;
    }

    __asm__ volatile("csrc mie, %0" :: "r"(0x80ull));    /* disable MTIE */
    __asm__ volatile("csrs mie, %0" :: "r"(0x08ull));    /* MSIE */

    /* Step 3: msip=1 -> MIP.MSIP -> M-mode software interrupt. */
    clint_msip_write(1);
    for (spin = 0; spin < 20000000u && soft_traps < 1; spin++)
        ;
    if (soft_traps < 1 || last_mip != MIP_MSIP) {
        tprintf("GS007_TICK_FAIL msip_irq_missing count=%u mip=0x%x\n",
                (unsigned int)soft_traps, (unsigned int)last_mip);
        finisher_exit();
        return 0;
    }

    tprintf("GS007_TICK_PASS timer_traps=%u soft_traps=%u last_timer_mip=0x%x\n",
            (unsigned int)timer_traps, (unsigned int)soft_traps, MIP_MTIP);
    finisher_exit();
    return 0;
}
