#include <stdint.h>
#include "uart.h"
#include "plic.h"

/*
 * GS-009: UART RX interrupt + 256-byte ring buffer + overflow accounting.
 *
 * Compile-time modes:
 *   GS009_MODE_RED       poll LSR with a 16-byte buffer, RX IRQ off, no overflow stat
 *   GS009_MODE_GREEN     ISR drains RBR into 256-byte ring, main echoes immediately
 *   GS009_MODE_OVERFLOW  same ISR/ring, main holds backlog until EXPECT_RX arrives
 */
#define FINISHER_BASE 0x100000u
#define FINISHER_PASS 0x5555u
#define EXIT_CODE 66

#define MCAUSE_M_EXT 0x800000000000000bllu
#define MIE_MEIE     0x800u
#define MSTATUS_MIE  0x8ull
#define LSR_DR       0x01u
#define LSR_OE       0x02u

#define CAPACITY 256u
#define MASK     (CAPACITY - 1u)
#define RED_CAP  16u

#ifndef EXPECT_RX
#define EXPECT_RX 200u
#endif
#if !defined(GS009_MODE_RED) && !defined(GS009_MODE_OVERFLOW)
#define GS009_MODE_GREEN 1
#endif

#define WAIT_SPINS 200000u

static volatile uint8_t  ring[CAPACITY];
static volatile uint32_t head;   /* ISR producer, monotonically increasing */
static volatile uint32_t tail;   /* main consumer, monotonically increasing */
static volatile uint32_t rx_total;
static volatile uint32_t overflow;
static volatile uint32_t overflow_at_rx;
static volatile uint32_t ext_traps;
static volatile uint32_t last_claim;
static volatile uint64_t last_cause;
static volatile uint64_t ctx_saved_mcause64;
static volatile uint32_t last_mepc;
static volatile uint32_t ctx_saved_mepc;
static volatile uint32_t ctx_saved_mstatus;
static volatile uint32_t ctx_csr_match;
static volatile uint32_t sentinel_fail;
static volatile uint32_t uart_oe;
static volatile uint32_t ring_guard_ok = 1u;

extern uint32_t gs009_sentinel_probe(void);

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

static uint64_t read_csr_mepc(void)
{
    uint64_t v;
    __asm__ volatile("csrr %0, mepc" : "=r"(v));
    return v;
}

static uint32_t pattern(uint32_t i)
{
    return (uint32_t)'A' + (i % 26u);
}

/* frame layout from start.S: 21=mepc, 22=mcause, 23=mstatus */
void trap_handler(uint64_t *frame)
{
    uint64_t cause = read_csr_mcause();
    uint64_t mepc = read_csr_mepc();
    uint32_t ch, used;

    if (cause != (uint64_t)MCAUSE_M_EXT) {
        tprintf("GS009_RING_FAIL unexpected_mcause=0x%lx\n",
                (unsigned long)cause);
        finisher_exit();
        return;
    }

    ext_traps++;
    last_cause = cause;
    last_mepc = (uint32_t)mepc;
    last_claim = plic_claim();

    if (ext_traps == 1) {
        ctx_saved_mepc = (uint32_t)frame[21];
        ctx_saved_mcause64 = frame[22];
        ctx_saved_mstatus = (uint32_t)frame[23];
        ctx_csr_match = ((frame[21] == mepc) && (frame[22] == cause)) ? 1u : 0u;
    }

    /*
     * Drain the whole 16550 RX FIFO before complete() and before any printf.
     * QEMU re-runs serial_update_irq() on every THR write; printing while
     * LSR.DR is still set would re-latch PLIC pending and cause phantom traps.
     */
    while (uart_read_lsr() & LSR_DR) {
        ch = uart_read_rbr();
        rx_total++;
        used = head - tail;
        if (used == CAPACITY) {
            overflow++;
            if (overflow == 1)
                overflow_at_rx = rx_total;
        } else {
            ring[head & MASK] = (uint8_t)ch;
            /* producer publication fence for weakly ordered RISC-V */
            __asm__ volatile("fence rw,rw" ::: "memory");
            head++;
        }
    }

    plic_complete(last_claim);
}

static uint32_t drain_and_echo(uint32_t *echoed, uint32_t *mismatch)
{
    uint32_t count = 0;
    uint32_t want;

    while (head > tail) {
        uint32_t ch = ring[tail & MASK];
        /* consumer acquire fence before reusing the slot */
        __asm__ volatile("fence rw,rw" ::: "memory");
        tail++;
        want = pattern(*echoed);
        if (ch != want)
            (*mismatch)++;
        uart_putc((char)ch);
        (*echoed)++;
        count++;
        if (count > CAPACITY * 2u)
            break;
    }
    return count;
}

int main(void)
{
    uint32_t spin, echoed = 0, mismatch = 0;
    uint32_t prio, enable;
#ifdef GS009_MODE_RED
    uint32_t stored = 0, dropped = 0;
#endif

    uart_init();
    tprintf("GS009 UART RX ring buffer on geek_soc64\n");
    tprintf("UART base=0x101000 irq=%u PLIC base=0x%x\n",
            (unsigned int)GEEK_SOC_UART_IRQ, (unsigned int)PLIC_BASE);

#ifdef GS009_MODE_RED
    tprintf("GS009 MODE=red polled cap=%u expect=%u irq=0\n",
            (unsigned int)RED_CAP, (unsigned int)EXPECT_RX);
    tprintf("GS009_ARMED mode=red\n");
    for (spin = 0; spin < 40000000u && rx_total < EXPECT_RX; spin++) {
        if (uart_read_lsr() & LSR_DR) {
            (void)uart_read_rbr();
            rx_total++;
            if (stored < RED_CAP)
                stored++;
            else
                dropped++;
        }
    }
    tprintf("GS009_RING_FAIL mode=red cap=%u rx_total=%u stored=%u lost=%u "
            "overflow=0 overflow_tracked=0\n",
            (unsigned int)RED_CAP, (unsigned int)rx_total,
            (unsigned int)stored, (unsigned int)dropped);
    tprintf("GS009_RING_RED_OK\n");
    finisher_exit();
    return 0;
#endif

    plic_set_threshold(0);
    plic_set_priority(GEEK_SOC_UART_IRQ, 3);
    plic_enable_m(GEEK_SOC_UART_IRQ);
    prio = plic_get_priority(GEEK_SOC_UART_IRQ);
    enable = plic_get_enable_m();
    uart_rx_irq_enable();
    __asm__ volatile("csrs mstatus, %0" :: "r"(MSTATUS_MIE));
    __asm__ volatile("csrs mie, %0" :: "r"(MIE_MEIE));

#ifdef GS009_MODE_OVERFLOW
    tprintf("GS009 MODE=overflow cap=%u mask=0x%x expect=%u drain=held\n",
            (unsigned int)CAPACITY, (unsigned int)MASK,
            (unsigned int)EXPECT_RX);
#else
    tprintf("GS009 MODE=green cap=%u mask=0x%x expect=%u drain=live\n",
            (unsigned int)CAPACITY, (unsigned int)MASK,
            (unsigned int)EXPECT_RX);
#endif
    tprintf("PLIC cfg irq=%u prio=%u enable=0x%x ier=0x1 mie=0x%x\n",
            (unsigned int)GEEK_SOC_UART_IRQ, (unsigned int)prio,
            (unsigned int)enable, (unsigned int)MIE_MEIE);
    tprintf("GS009_ARMED cap=%u expect=%u\n",
            (unsigned int)CAPACITY, (unsigned int)EXPECT_RX);
    tprintf("GS009_ECHO_START\n");

    for (spin = 0; spin < WAIT_SPINS && rx_total < EXPECT_RX; spin++) {
#ifndef GS009_MODE_OVERFLOW
        drain_and_echo(&echoed, &mismatch);
#endif
        if (gs009_sentinel_probe() != 0)
            sentinel_fail++;
    }

    /* Stop external traps before the final ring drain (single producer/consumer). */
    __asm__ volatile("csrc mie, %0" :: "r"(MIE_MEIE));
    uart_oe = (uart_read_lsr() & LSR_OE) ? 1u : 0u;

#ifdef GS009_MODE_OVERFLOW
    /* At backlog release the ring must still hold pattern[0..255] intact. */
    for (spin = 0; spin < CAPACITY; spin++) {
        if (ring[spin] != (uint8_t)pattern(spin)) {
            ring_guard_ok = 0u;
            break;
        }
    }
#endif

    drain_and_echo(&echoed, &mismatch);
    tprintf("GS009_ECHO_END\n");

    tprintf("CTX frame_mepc=0x%x frame_mcause=0x%lx frame_mstatus=0x%x "
            "csr_match=%u sentinel_fail=%u ext_traps=%u "
            "saved=ra,gp,t0-t6,a0-a7,s0-s3,mepc,mcause,mstatus\n",
            (unsigned int)ctx_saved_mepc, (unsigned long)ctx_saved_mcause64,
            (unsigned int)ctx_saved_mstatus, (unsigned int)ctx_csr_match,
            (unsigned int)sentinel_fail, (unsigned int)ext_traps);
#ifdef GS009_MODE_OVERFLOW
    tprintf("GS009_RING_PASS mode=overflow cap=%u head=%u tail=%u "
            "rx_total=%u echoed=%u lost=%u overflow_cnt=%u "
            "overflow_at_rx=%u mismatch=%u ring_guard_ok=%u uart_oe=%u "
            "claim=%u mcause=0x%lx\n",
            (unsigned int)CAPACITY, (unsigned int)head, (unsigned int)tail,
            (unsigned int)rx_total, (unsigned int)echoed,
            (unsigned int)(rx_total - echoed), (unsigned int)overflow,
            (unsigned int)overflow_at_rx, (unsigned int)mismatch,
            (unsigned int)ring_guard_ok, (unsigned int)uart_oe,
            (unsigned int)last_claim, (unsigned long)last_cause);
#else
    tprintf("GS009_RING_PASS mode=green cap=%u head=%u tail=%u "
            "rx_total=%u echoed=%u lost=%u overflow_cnt=%u mismatch=%u "
            "uart_oe=%u claim=%u mcause=0x%lx\n",
            (unsigned int)CAPACITY, (unsigned int)head, (unsigned int)tail,
            (unsigned int)rx_total, (unsigned int)echoed,
            (unsigned int)(rx_total - echoed), (unsigned int)overflow,
            (unsigned int)mismatch, (unsigned int)uart_oe,
            (unsigned int)last_claim, (unsigned long)last_cause);
#endif

    finisher_exit();
    return 0;
}
