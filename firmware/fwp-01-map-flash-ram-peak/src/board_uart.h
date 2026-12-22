#ifndef FWP01_BOARD_UART_H
#define FWP01_BOARD_UART_H

#include "fwp_types.h"

void uart_putc(char c);
void uart_puts(const char *s);
void uart_put_hex32(uint32_t value);
void qemu_exit(void);

#endif
