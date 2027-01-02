/*
 * gs007: minimal ACLINT (MTIMER + MSWI) driver for geek_soc64.
 * mtime is a virtual-clock tick counter (10 MHz timebase in QEMU),
 * not a cycle-accurate hardware timer.
 */

#include <stdint.h>
#include "clint.h"

uint64_t clint_mtime(void)
{
    return *(volatile uint64_t *)CLINT_MTIME;
}

void clint_set_mtimecmp(uint64_t value)
{
    *(volatile uint64_t *)CLINT_MTIMECMP = value;
}

uint32_t clint_msip_read(void)
{
    return *(volatile uint32_t *)CLINT_MSIP;
}

void clint_msip_write(uint32_t value)
{
    *(volatile uint32_t *)CLINT_MSIP = value;
}
