#ifndef GS007_UART_H
#define GS007_UART_H

/* 16550A MMIO base inside the geek_soc64 MMIO window */
#define UART_BASE 0x101000u

void uart_init(void);
void uart_putc(char c);
int tprintf(const char *fmt, ...);

#endif
