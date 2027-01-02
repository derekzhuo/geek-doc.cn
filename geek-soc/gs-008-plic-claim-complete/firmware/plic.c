/*
 * gs008: minimal SiFive PLIC driver for geek_soc64 (M-mode, hart 0).
 */
#include <stdint.h>
#include "plic.h"

#define REG32(addr) (*(volatile uint32_t *)(unsigned long)(addr))

void plic_set_priority(uint32_t irq, uint32_t prio)
{
    REG32(PLIC_PRIORITY(irq)) = prio;
}

uint32_t plic_get_priority(uint32_t irq)
{
    return REG32(PLIC_PRIORITY(irq));
}

void plic_set_threshold(uint32_t thr)
{
    REG32(PLIC_THRESHOLD_M) = thr;
}

void plic_enable_m(uint32_t irq)
{
    uint32_t v = REG32(PLIC_ENABLE_M);
    v |= (1u << irq);
    REG32(PLIC_ENABLE_M) = v;
}

void plic_disable_m(uint32_t irq)
{
    uint32_t v = REG32(PLIC_ENABLE_M);
    v &= ~(1u << irq);
    REG32(PLIC_ENABLE_M) = v;
}

uint32_t plic_get_enable_m(void)
{
    return REG32(PLIC_ENABLE_M);
}

uint32_t plic_get_pending(void)
{
    return REG32(PLIC_PENDING);
}

uint32_t plic_claim(void)
{
    return REG32(PLIC_CLAIM_M);
}

void plic_complete(uint32_t irq)
{
    REG32(PLIC_COMPLETE_M) = irq;
}
