/* Direct x86 CF8/CFC PCI configuration read probe (read-only).
 * Build: gcc -O2 -Wall -o cf8_probe cf8_probe.c
 * Note: glibc sys/io.h prototypes are outl(value, port), inl(port).
 */
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/io.h>

#define CF8 0xCF8
#define CFC 0xCFC

static uint32_t make_cf8(unsigned bus, unsigned dev, unsigned fn, unsigned reg)
{
    return 0x80000000u | ((uint32_t)bus << 16) | ((uint32_t)dev << 11) |
           ((uint32_t)fn << 8) | ((uint32_t)reg & 0xFCu);
}

static void do_read(const char *seq, const char *mode,
                    unsigned bus, unsigned dev, unsigned fn,
                    unsigned reg_req, uint32_t cf8)
{
    outl(cf8, CF8);
    uint32_t cf8_rb = inl(CF8);
    uint32_t val = inl(CFC);
    printf("PB004_PORT seq=%s mode=%s bus=%u dev=%u fn=%u reg=0x%02x "
           "cf8=0x%08x rb=0x%08x val=0x%08x\n",
           seq, mode, bus, dev, fn, reg_req, cf8, cf8_rb, val);
    fflush(stdout);
}

int main(void)
{
    if (iopl(3) != 0) {
        printf("PB004_PORT_ERROR iopl=3 errno=%d msg=%s\n", errno, strerror(errno));
        return 1;
    }
    do_read("01", "dword", 0, 2, 0, 0x00, make_cf8(0, 2, 0, 0x00));
    do_read("02", "dword", 0, 3, 0, 0x18, make_cf8(0, 3, 0, 0x18));
    do_read("03", "dword", 1, 2, 0, 0x00, make_cf8(1, 2, 0, 0x00));
    do_read("04", "dword", 1, 1, 0, 0x18, make_cf8(1, 1, 0, 0x18));
    do_read("05", "dword", 2, 1, 0, 0x00, make_cf8(2, 1, 0, 0x00));
    do_read("06", "dword", 3, 0, 0, 0x00, make_cf8(3, 0, 0, 0x00));
    do_read("07", "dword", 1, 5, 0, 0x00, make_cf8(1, 5, 0, 0x00));
    do_read("08", "disabled", 1, 2, 0, 0x00, make_cf8(1, 2, 0, 0x00) & 0x7FFFFFFFu);
    do_read("09", "misaligned", 1, 2, 0, 0x01, make_cf8(1, 2, 0, 0x00) | 0x01u);
    do_read("10", "dword", 1, 2, 0, 0x04, make_cf8(1, 2, 0, 0x04));

    /* Narrower accesses at the data port: latch VGA 00:02.0 dword 0. */
    uint32_t cf8 = make_cf8(0, 2, 0, 0x00);
    outl(cf8, CF8);
    uint32_t rb = inl(CF8);
    uint32_t word = inw(CFC);
    printf("PB004_ACC seq=11 width=2 port=0xcfc cf8=0x%08x rb=0x%08x val=0x%04x\n",
           cf8, rb, word);
    outl(cf8, CF8);
    rb = inl(CF8);
    uint32_t b0 = inb(CFC);
    printf("PB004_ACC seq=12 width=1 port=0xcfc cf8=0x%08x rb=0x%08x val=0x%02x\n",
           cf8, rb, b0);
    outl(cf8, CF8);
    rb = inl(CF8);
    uint32_t b2 = inb(0xCFE);
    printf("PB004_ACC seq=13 width=1 port=0xcfe cf8=0x%08x rb=0x%08x val=0x%02x\n",
           cf8, rb, b2);
    fflush(stdout);
    return 0;
}
