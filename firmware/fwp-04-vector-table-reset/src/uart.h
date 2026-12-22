#ifndef FWP04_UART_H
#define FWP04_UART_H

#include <stdint.h>

void uart_putc(char c);
void uart_puts(const char *s);
void uart_put_hex32(uint32_t value);

#endif
