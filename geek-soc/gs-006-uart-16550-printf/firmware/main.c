#include <stdint.h>
#include "uart.h"

/* finisher word: (exit_code << 16) | status, FINISHER_PASS = 0x5555 */
#define FINISHER_BASE 0x100000u
#define FINISHER_PASS 0x5555u
#define EXIT_CODE 66

static void finisher_exit(void)
{
    *(volatile uint32_t *)FINISHER_BASE = ((uint32_t)EXIT_CODE << 16) | FINISHER_PASS;
}

int main(void)
{
    uart_init();
    tprintf("GS006 16550 UART printf over geek_soc64\n");
    tprintf("uart base = 0x%x, lsr poll bit = 0x%x\n", UART_BASE, 0x20);
    tprintf("hex upper: 0x%X, signed: %d, str: %s\n", 0x101000, -42, "bare-metal");
    tprintf("chars one by one: %c%c%c\n", 'g', 's', '6');
    finisher_exit();
    return 0;
}
