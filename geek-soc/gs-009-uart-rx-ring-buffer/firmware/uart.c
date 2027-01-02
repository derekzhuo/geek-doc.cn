/*
 * gs008: minimal 16550 driver + freestanding printf, MMIO at 0x101000.
 */

#include <stdint.h>
#include <stdarg.h>
#include "uart.h"

#define REG(n) (*(volatile uint8_t *)(UART_BASE + (n)))

#define R_RBR 0 /* receive buffer (read), divisor LSB when DLAB    */
#define R_THR 0 /* transmit holding (write), divisor LSB when DLAB  */
#define R_IER 1 /* interrupt enable, divisor MSB when DLAB          */
#define R_IIR 2 /* interrupt identification (read), FCR (write)     */
#define R_FCR 2 /* FIFO control                                     */
#define R_LCR 3 /* line control                                     */
#define R_LSR 5 /* line status                                      */

#define LSR_THRE 0x20 /* transmit holding register empty */
#define IER_RDI  0x01 /* received data available interrupt */

void uart_init(void)
{
    REG(R_IER) = 0x00; /* polled mode first, then main enables RX IRQ */
    REG(R_LCR) = 0x03; /* 8 data bits, 1 stop bit, no parity, DLAB=0 */
    REG(R_FCR) = 0x07; /* enable + reset FIFOs, trigger level = 1 byte */
}

void uart_rx_irq_enable(void)
{
    REG(R_IER) = IER_RDI;
}

uint32_t uart_read_iir(void)
{
    return REG(R_IIR);
}

uint32_t uart_read_lsr(void)
{
    return REG(R_LSR);
}

uint32_t uart_read_rbr(void)
{
    return REG(R_RBR);
}

/* noinline keeps a real symbol so gdbstub breakpoints land on the THR path */
__attribute__((noinline)) void uart_putc(char c)
{
    while (!(REG(R_LSR) & LSR_THRE))
        ;
    REG(R_THR) = (uint8_t)c;
}

static void puts_nl(const char *s)
{
    while (*s)
        uart_putc(*s++);
}

/* digits of a 64-bit value in a given base, no leading zeros */
static void put_uint(uint64_t v, unsigned base, int uppercase)
{
    char buf[24];
    const char *digits = uppercase ? "0123456789ABCDEF" : "0123456789abcdef";
    int i = 0;

    if (v == 0)
        buf[i++] = '0';
    while (v) {
        buf[i++] = digits[v % base];
        v /= base;
    }
    while (i--)
        uart_putc(buf[i]);
}

static void put_int(int64_t v)
{
    if (v < 0) {
        uart_putc('-');
        put_uint((uint64_t)(-(v + 1)) + 1, 10, 0);
    } else {
        put_uint((uint64_t)v, 10, 0);
    }
}

/* minimal printf: %s %c %d %i %u %x %X %p %% */
int tprintf(const char *fmt, ...)
{
    va_list ap;
    int out = 0;

    va_start(ap, fmt);
    for (; *fmt; fmt++) {
        if (*fmt != '%') {
            uart_putc(*fmt);
            out++;
            continue;
        }
        fmt++;
        switch (*fmt) {
        case 's': {
            const char *s = va_arg(ap, const char *);
            puts_nl(s ? s : "(null)");
            while (s && *s++) out++;
            break;
        }
        case 'c':
            uart_putc((char)va_arg(ap, int));
            out++;
            break;
        case 'd':
        case 'i':
            put_int(va_arg(ap, int));
            break;
        case 'u':
            put_uint(va_arg(ap, unsigned int), 10, 0);
            break;
        case 'x':
            put_uint(va_arg(ap, unsigned int), 16, 0);
            break;
        case 'X':
            put_uint(va_arg(ap, unsigned int), 16, 1);
            break;
        case 'l':
            fmt++;
            switch (*fmt) {
            case 'u':
                put_uint(va_arg(ap, unsigned long), 10, 0);
                break;
            case 'x':
                put_uint(va_arg(ap, unsigned long), 16, 0);
                break;
            case 'X':
                put_uint(va_arg(ap, unsigned long), 16, 1);
                break;
            default:
                put_uint(va_arg(ap, unsigned long), 16, 0);
                break;
            }
            break;
        case 'p':
            puts_nl("0x");
            put_uint((uint64_t)va_arg(ap, void *), 16, 0);
            break;
        case '%':
            uart_putc('%');
            out++;
            break;
        case '\0':
            va_end(ap);
            return out;
        default:
            uart_putc('%');
            uart_putc(*fmt);
            out += 2;
            break;
        }
        out++;
    }
    va_end(ap);
    return out;
}
