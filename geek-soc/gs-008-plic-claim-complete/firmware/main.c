#include <stdint.h>
#include "uart.h"
#include "plic.h"

/* finisher word: (exit_code << 16) | status, FINISHER_PASS = 0x5555 */
#define FINISHER_BASE 0x100000u
#define FINISHER_PASS 0x5555u
#define EXIT_CODE 66

#define MCAUSE_M_EXT 0x800000000000000bllu
#define MIP_MEIP     0x800u   /* bit 11: machine external interrupt pending */
#define MIE_MEIE     0x800u   /* bit 11: machine external interrupt enable  */
#define MSTATUS_MIE  0x8ull   /* global machine interrupt enable           */

#ifndef EXPECTED_RX
#define EXPECTED_RX 1
#endif

#define WAIT_SPINS 100000000u
#define POST_SPINS  500000u

static volatile uint32_t ext_traps;
static volatile uint32_t last_claim;
static volatile uint32_t last_pending;
static volatile uint32_t last_iir;
static volatile uint32_t last_lsr;
static volatile uint32_t first_char;
static volatile uint32_t last_char;
static volatile uint64_t last_cause;
static volatile uint64_t last_mepc;
static volatile uint32_t last_mip;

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

static uint64_t read_csr_mip(void)
{
    uint64_t v;
    __asm__ volatile("csrr %0, mip" : "=r"(v));
    return v;
}

void trap_handler(void)
{
    uint64_t cause = read_csr_mcause();
    uint64_t mepc = read_csr_mepc();
    uint64_t mip = read_csr_mip();
    uint32_t claim, pending, iir, lsr, ch;

    if (cause != (uint64_t)MCAUSE_M_EXT) {
        tprintf("GS008_PLIC_FAIL unexpected_mcause=0x%lx\n",
                (unsigned long)cause);
        finisher_exit();
        return;
    }

    ext_traps++;
    last_cause = cause;
    last_mepc = mepc;
    last_mip = (uint32_t)mip;

    /* Claim atomically returns the highest-priority pending IRQ and clears it. */
    claim = plic_claim();
    pending = plic_get_pending();
    iir = uart_read_iir();
    lsr = uart_read_lsr();

    last_claim = claim;
    last_pending = pending;
    last_iir = iir;
    last_lsr = lsr;

    /*
     * Drain RBR and complete BEFORE any tprintf: QEMU's 16550 calls
     * serial_update_irq() on every THR write, so printing while LSR.DR is
     * still set would re-raise the level into PLIC and produce a spurious
     * second claim after complete().
     */
    ch = uart_read_rbr();
    if (ext_traps == 1)
        first_char = ch;
    last_char = ch;
    plic_complete(claim);

    tprintf("TRAP ext #%u mcause=0x%lx mepc=0x%lx mip=0x%x claim=%u "
            "pending=0x%x iir=0x%x lsr=0x%x\n",
            (unsigned int)ext_traps, (unsigned long)cause,
            (unsigned long)mepc, (unsigned int)mip,
            (unsigned int)claim, (unsigned int)pending,
            (unsigned int)iir, (unsigned int)lsr);
    tprintf("RX #%u ch=%u ascii=%c post_pending=0x%x\n",
            (unsigned int)ext_traps, (unsigned int)ch,
            (ch >= 32 && ch < 127) ? (char)ch : '.',
            (unsigned int)plic_get_pending());
}

int main(void)
{
    uint32_t prio, enable, pending, spin;

    uart_init();
    tprintf("GS008 PLIC claim/complete test on geek_soc64\n");
    tprintf("PLIC base=0x%x prio=0x%x pending=0x%x enable=0x%x "
            "threshold=0x%x claim=0x%x\n",
            PLIC_BASE, PLIC_PRIORITY(GEEK_SOC_UART_IRQ),
            PLIC_PENDING, PLIC_ENABLE_M, PLIC_THRESHOLD_M, PLIC_CLAIM_M);
    tprintf("UART base=0x101000 irq=%u expected_rx=%u\n",
            (unsigned int)GEEK_SOC_UART_IRQ, (unsigned int)EXPECTED_RX);

    /* Step 1: priority, threshold and M-mode enable bit. */
    plic_set_threshold(0);
    plic_set_priority(GEEK_SOC_UART_IRQ, 3);
    plic_enable_m(GEEK_SOC_UART_IRQ);
    prio = plic_get_priority(GEEK_SOC_UART_IRQ);
    enable = plic_get_enable_m();
    pending = plic_get_pending();
    tprintf("PLIC cfg irq=%u prio=%u enable=0x%x threshold=0 pending=0x%x\n",
            (unsigned int)GEEK_SOC_UART_IRQ, (unsigned int)prio,
            (unsigned int)enable, (unsigned int)pending);

    /* Step 2: UART RX interrupt + CSR enable. */
    uart_rx_irq_enable();
    __asm__ volatile("csrs mstatus, %0" :: "r"(MSTATUS_MIE));
    __asm__ volatile("csrs mie, %0" :: "r"(MIE_MEIE));
    tprintf("GS008_ARMED irq=%u ier=0x1 mie=0x%x mstatus_mie=1\n",
            (unsigned int)GEEK_SOC_UART_IRQ, (unsigned int)MIE_MEIE);

    /* Step 3: wait for host to inject characters on the serial chardev. */
    for (spin = 0; spin < WAIT_SPINS && ext_traps < EXPECTED_RX; spin++)
        ;

    /* Mask external interrupts before checking for duplicate traps. */
    __asm__ volatile("csrc mie, %0" :: "r"(MIE_MEIE));
    uint32_t traps_at_mask = ext_traps;
    for (spin = 0; spin < POST_SPINS; spin++)
        ;
    uint32_t repeat_traps = ext_traps - traps_at_mask;

    if (traps_at_mask == 0) {
        tprintf("GS008_PLIC_FAIL no_external_trap claim=0 mcause=0x0 "
                "prio=%u enable=0x%x\n", (unsigned int)prio,
                (unsigned int)enable);
        tprintf("GS008_PLIC_RED_OK\n");
        finisher_exit();
        return 0;
    }

    if (traps_at_mask != EXPECTED_RX || last_cause != (uint64_t)MCAUSE_M_EXT ||
        last_claim != GEEK_SOC_UART_IRQ || repeat_traps != 0 ||
        last_pending != 0 || (last_mip & MIP_MEIP) != MIP_MEIP) {
        tprintf("GS008_PLIC_FAIL assertion traps=%u expected=%u claim=%u "
                "repeat=%u pending=0x%x mip=0x%x\n",
                (unsigned int)traps_at_mask, (unsigned int)EXPECTED_RX,
                (unsigned int)last_claim, (unsigned int)repeat_traps,
                (unsigned int)last_pending, (unsigned int)last_mip);
        finisher_exit();
        return 0;
    }

    tprintf("GS008_PLIC_PASS ext_traps=%u claim=%u repeat=%u "
            "first_ch=%u last_ch=%u mcause=0x%lx mepc=0x%lx\n",
            (unsigned int)traps_at_mask, (unsigned int)last_claim,
            (unsigned int)repeat_traps, (unsigned int)first_char,
            (unsigned int)last_char, (unsigned long)last_cause,
            (unsigned long)last_mepc);
    finisher_exit();
    return 0;
}
