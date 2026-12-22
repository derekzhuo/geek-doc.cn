#include <stdint.h>

#define STACK_FILL_VALUE 0xA5A5A5A5u
#define GUARD_INIT_VALUE 0xDEADBEEFu
#define PROBE_WRITE_VALUE 0x5A5A5A5Au
#define GUARD_WORDS 16

#define SYSCTL_RCGC1 (*(volatile uint32_t *)0x400FE104u)
#define UART0_DR (*(volatile uint32_t *)0x4000C000u)
#define UART0_FR (*(volatile uint32_t *)0x4000C018u)
#define UART0_IBRD (*(volatile uint32_t *)0x4000C024u)
#define UART0_FBRD (*(volatile uint32_t *)0x4000C028u)
#define UART0_LCRH (*(volatile uint32_t *)0x4000C02Cu)
#define UART0_CR (*(volatile uint32_t *)0x4000C030u)

extern uint32_t _stack_start;
extern uint32_t _stack_end;
extern uint32_t _guard_start;
extern uint32_t _guard_end;

__attribute__((section(".stack_guard"), used))
volatile uint32_t below_stack[GUARD_WORDS];

static volatile uint32_t peak_sp;
static volatile uint32_t probe_checksum;

static void uart_putc(char c)
{
    while ((UART0_FR & (1u << 5)) != 0u) {
    }
    UART0_DR = (uint32_t)(uint8_t)c;
}

static void uart_puts(const char *s)
{
    while (*s != '\0') {
        uart_putc(*s++);
    }
}

static void uart_put_hex(uint32_t value)
{
    static const char digits[] = "0123456789abcdef";
    int shift;

    uart_puts("0x");
    for (shift = 28; shift >= 0; shift -= 4) {
        uart_putc(digits[(value >> shift) & 0xfu]);
    }
}

static void uart_put_dec(uint32_t value)
{
    char digits[10];
    uint32_t count = 0;

    do {
        digits[count++] = (char)('0' + (value % 10u));
        value /= 10u;
    } while (value != 0u);

    while (count > 0u) {
        uart_putc(digits[--count]);
    }
}

static void print_value(const char *name, uint32_t value)
{
    uart_puts(name);
    uart_put_hex(value);
    uart_puts("\n");
}

static void uart_init(void)
{
    SYSCTL_RCGC1 |= 1u;
    UART0_CR = 0u;
    UART0_IBRD = 6u;
    UART0_FBRD = 33u;
    UART0_LCRH = (3u << 5) | (1u << 4);
    UART0_CR = (1u << 9) | (1u << 8) | 1u;
}

static uint32_t stack_free_bytes(void)
{
    const uint32_t *p = (const uint32_t *)&_stack_start;
    const uint32_t *end = (const uint32_t *)&_stack_end;

    while ((p < end) && (*p == STACK_FILL_VALUE)) {
        ++p;
    }
    return (uint32_t)((uintptr_t)p - (uintptr_t)&_stack_start);
}

static uint32_t guard_changed_words(void)
{
    uint32_t i;
    uint32_t changed = 0;

    for (i = 0; i < GUARD_WORDS; ++i) {
        if (below_stack[i] != GUARD_INIT_VALUE) {
            ++changed;
        }
    }
    return changed;
}

static void report_guard(uint32_t poll)
{
    int i;
    int first_hit = -1;
    uint32_t changed = guard_changed_words();

    for (i = GUARD_WORDS - 1; i >= 0; --i) {
        if (below_stack[i] != GUARD_INIT_VALUE) {
            first_hit = i;
            break;
        }
    }

    uart_puts("GUARD_CHECK poll=");
    uart_put_dec(poll);
    uart_puts(" changed_words=");
    uart_put_dec(changed);
    uart_puts(" first_hit_index=");
    uart_put_dec(first_hit < 0 ? 0u : (uint32_t)first_hit);
    uart_puts(" first_hit_addr=");
    if (first_hit < 0) {
        uart_puts("none");
    } else {
        uart_put_hex((uint32_t)(uintptr_t)&below_stack[first_hit]);
    }
    uart_puts(" first_hit_value=");
    if (first_hit < 0) {
        uart_puts("none");
    } else {
        uart_put_hex(below_stack[first_hit]);
    }
    uart_puts("\n");
}

__attribute__((noinline))
static void probe_work(void)
{
    volatile uint32_t frame[PROBE_WORDS];
    uint32_t i;
    uint32_t sp;

    for (i = PROBE_WORDS; i > 0u; --i) {
        frame[i - 1u] = PROBE_WRITE_VALUE;
    }

    probe_checksum = frame[0] + frame[PROBE_WORDS - 1u];
    __asm volatile("mov %0, sp" : "=r"(sp));
    peak_sp = sp;
}

void HardFault_Handler(void)
{
    uart_puts("HARDFAULT\n");
    for (;;) {
    }
}

int main(void)
{
    uint32_t stack_size;
    uint32_t free_before;
    uint32_t free_after;
    uint32_t used_inside;
    uint32_t peak_span;
    uint32_t i;

    uart_init();
    for (i = 0; i < GUARD_WORDS; ++i) {
        below_stack[i] = GUARD_INIT_VALUE;
    }

    stack_size = (uint32_t)((uintptr_t)&_stack_end - (uintptr_t)&_stack_start);
    uart_puts("FWP03_BOOT mode=" MODE_NAME "\n");
    print_value("STACK_START ", (uint32_t)(uintptr_t)&_stack_start);
    print_value("STACK_END ", (uint32_t)(uintptr_t)&_stack_end);
    print_value("STACK_SIZE ", stack_size);
    print_value("GUARD_START ", (uint32_t)(uintptr_t)&_guard_start);
    print_value("GUARD_END ", (uint32_t)(uintptr_t)&_guard_end);
    print_value("GUARD_WORDS ", GUARD_WORDS);
    print_value("PROBE_BYTES ", PROBE_WORDS * 4u);
    print_value("FILL_VALUE ", STACK_FILL_VALUE);

    free_before = stack_free_bytes();
    print_value("WATERMARK point=before_probe free_bytes=", free_before);

    probe_work();
    uart_puts("PROBE_RETURNED\n");

    report_guard(1);
    for (i = 0; i < GUARD_WORDS; ++i) {
        uart_puts("GUARD[");
        uart_put_dec(i);
        uart_puts("] addr=");
        uart_put_hex((uint32_t)(uintptr_t)&below_stack[i]);
        uart_puts(" value=");
        uart_put_hex(below_stack[i]);
        uart_puts("\n");
    }

    free_after = stack_free_bytes();
    used_inside = stack_size - free_after;
    peak_span = (uint32_t)((uintptr_t)&_stack_end - peak_sp);
    print_value("WATERMARK point=after_probe free_bytes=", free_after);
    print_value("WATERMARK point=after_probe used_inside=", used_inside);
    print_value("PEAK_SP ", peak_sp);
    print_value("PEAK_SPAN ", peak_span);
    print_value("PEAK_BEYOND_START ", peak_span > stack_size ? peak_span - stack_size : 0u);
    print_value("PROBE_CHECKSUM ", probe_checksum);
    uart_puts("HARDFAULT no\n");
    uart_puts("RUN_DONE\n");

    for (;;) {
    }
}
