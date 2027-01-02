#ifndef GS008_UART_H
#define GS008_UART_H

/* 16550A MMIO base inside the geek_soc64 MMIO window */
#define UART_BASE 0x101000u

void uart_init(void);
void uart_putc(char c);
int tprintf(const char *fmt, ...);
void uart_rx_irq_enable(void);
uint32_t uart_read_iir(void);
uint32_t uart_read_lsr(void);
uint32_t uart_read_rbr(void);

#endif
