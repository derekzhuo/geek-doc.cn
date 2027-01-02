#ifndef GS007_CLINT_H
#define GS007_CLINT_H

#include <stdint.h>

/*
 * ACLINT MTIMER + MSWI inside the geek_soc64 64 KiB MMIO window:
 *   window base 0x100000
 *   mtimecmp    0x102000 (8-byte, hart 0, timecmp_base +0x0)
 *   mtime       0x109ff8 (8-byte, time_base +0x7ff8)
 *   msip        0x10c000 (4-byte, hart 0)
 */
#define CLINT_MTIMECMP 0x102000u
#define CLINT_MTIME    0x109ff8u
#define CLINT_MSIP     0x10c000u

uint64_t clint_mtime(void);
void clint_set_mtimecmp(uint64_t value);
uint32_t clint_msip_read(void);
void clint_msip_write(uint32_t value);

#endif
