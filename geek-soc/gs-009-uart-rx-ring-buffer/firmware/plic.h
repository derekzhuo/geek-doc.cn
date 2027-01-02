#ifndef GS008_PLIC_H
#define GS008_PLIC_H

/*
 * SiFive PLIC mapped into geek_soc64 mmio_window at offset 0xa000.
 * 4 sources (0 reserved, 3 = 16550 UART IRQ), 7 priority levels,
 * 1 M-mode context (hart 0), aperture 0x2000.
 */
#define PLIC_BASE        0x10a000u
#define PLIC_PRIORITY(n) (PLIC_BASE + 0x0000u + ((n) << 2))
#define PLIC_PENDING     (PLIC_BASE + 0x0010u)
#define PLIC_ENABLE_M    (PLIC_BASE + 0x0020u)
#define PLIC_THRESHOLD_M (PLIC_BASE + 0x1000u)
#define PLIC_CLAIM_M     (PLIC_BASE + 0x1004u)
#define PLIC_COMPLETE_M  (PLIC_BASE + 0x1004u)

#define GEEK_SOC_UART_IRQ 3u

void plic_set_priority(uint32_t irq, uint32_t prio);
uint32_t plic_get_priority(uint32_t irq);
void plic_set_threshold(uint32_t thr);
void plic_enable_m(uint32_t irq);
void plic_disable_m(uint32_t irq);
uint32_t plic_get_enable_m(void);
uint32_t plic_get_pending(void);
uint32_t plic_claim(void);
void plic_complete(uint32_t irq);

#endif
