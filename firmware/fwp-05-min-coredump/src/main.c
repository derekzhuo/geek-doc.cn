#include <stdint.h>

#define UART0_DR    (*(volatile uint32_t *)0x4000C000u)
#define UART0_FR    (*(volatile uint32_t *)0x4000C018u)
#define UART0_CTL   (*(volatile uint32_t *)0x4000C030u)
#define RCGC1       (*(volatile uint32_t *)0x400FE104u)

#define SCB_SHCSR   (*(volatile uint32_t *)0xE000ED24u)
#define SCB_CFSR    (*(volatile uint32_t *)0xE000ED28u)
#define SCB_HFSR    (*(volatile uint32_t *)0xE000ED2Cu)
#define SCB_MMFAR   (*(volatile uint32_t *)0xE000ED34u)
#define SCB_BFAR    (*(volatile uint32_t *)0xE000ED38u)

#ifndef DUMP_STACK_BYTES
#define DUMP_STACK_BYTES 128u
#endif

#ifndef DUMP_RAM_BYTES
#define DUMP_RAM_BYTES 0u
#endif

#define HEADER_LEN       64u
#define REGS_OFFSET      64u
#define REGS_LEN         64u
#define DATA_OFFSET      128u
#define TRAILER_LEN      8u
#define DUMP_BUF_LEN     1024u
#define TASK_STACK_WORDS 512u
#define KEY_RAM_LEN      64u

#define FLAG_STACK_VALID 0x01u
#define FLAG_RAM_VALID   0x02u
#define FLAG_STACK_CLAMPED 0x04u

typedef struct {
    uint32_t r0;
    uint32_t r1;
    uint32_t r2;
    uint32_t r3;
    uint32_t r12;
    uint32_t lr;
    uint32_t pc;
    uint32_t xpsr;
} exception_frame_t;

static uint32_t task_stack[TASK_STACK_WORDS] __attribute__((aligned(8)));
static uint8_t key_ram[KEY_RAM_LEN];
static uint8_t dump_buf[DUMP_BUF_LEN];

static void uart_putc(char c)
{
    while (UART0_FR & (1u << 5)) {
    }
    UART0_DR = (uint32_t)(uint8_t)c;
}

static void uart_puts(const char *s)
{
    while (*s != '\0') {
        if (*s == '\n') {
            uart_putc('\r');
        }
        uart_putc(*s++);
    }
}

static void put_hex32(uint32_t value)
{
    static const char digits[] = "0123456789ABCDEF";
    int shift;

    uart_puts("0x");
    for (shift = 28; shift >= 0; shift -= 4) {
        uart_putc(digits[(value >> shift) & 0xFu]);
    }
}

static void print_u32(const char *name, uint32_t value)
{
    uart_puts(name);
    put_hex32(value);
    uart_puts("\n");
}

static uint32_t read_psp(void)
{
    uint32_t value;
    __asm volatile("mrs %0, psp" : "=r"(value));
    return value;
}

static void uart_init(void)
{
    volatile uint32_t delay;

    RCGC1 |= 1u;
    for (delay = 0; delay < 1000u; ++delay) {
    }
    UART0_CTL = (1u << 0) | (1u << 8) | (1u << 9);
}

static void write_u16(uint8_t *p, uint16_t value)
{
    p[0] = (uint8_t)value;
    p[1] = (uint8_t)(value >> 8);
}

static void write_u32(uint8_t *p, uint32_t value)
{
    p[0] = (uint8_t)value;
    p[1] = (uint8_t)(value >> 8);
    p[2] = (uint8_t)(value >> 16);
    p[3] = (uint8_t)(value >> 24);
}

static uint32_t crc32_ieee(const uint8_t *data, uint32_t len)
{
    uint32_t crc = 0xFFFFFFFFu;
    uint32_t i;
    unsigned bit;

    for (i = 0; i < len; ++i) {
        crc ^= data[i];
        for (bit = 0; bit < 8; ++bit) {
            if (crc & 1u) {
                crc = (crc >> 1) ^ 0xEDB88320u;
            } else {
                crc >>= 1;
            }
        }
    }
    return ~crc;
}

__attribute__((noinline, used)) static void trigger_usage_fault(void)
{
    __asm volatile(
        "ldr r0, =0x11111111\n"
        "ldr r1, =0x22222222\n"
        "ldr r2, =0x33333333\n"
        "ldr r3, =0x44444444\n"
        "ldr r12, =0x55555555\n"
        "fault_udf:\n"
        ".word 0xde00\n"
        :
        :
        : "r0", "r1", "r2", "r3", "r12", "memory");
}

__attribute__((noinline)) static void stack_stage_b(void)
{
    volatile uint32_t pad[24];
    uint32_t i;

    for (i = 0; i < 24; ++i) {
        pad[i] = 0xB0000000u + i;
    }
    (void)pad[23];
    trigger_usage_fault();
}

__attribute__((noinline)) static void stack_stage_a(void)
{
    volatile uint32_t pad[48];
    uint32_t i;

    for (i = 0; i < 48; ++i) {
        pad[i] = 0xA0000000u + i;
    }
    (void)pad[47];
    stack_stage_b();
}

void fault_entry_c(uint32_t *frame_words, uint32_t exc_return,
                   uint32_t handler_xpsr, uint32_t handler_msp)
{
    exception_frame_t *frame = (exception_frame_t *)frame_words;
    uint32_t frame_ptr = (uint32_t)frame_words;
    uint32_t stack_bottom = (uint32_t)task_stack;
    uint32_t stack_top = stack_bottom + sizeof(task_stack);
    uint32_t stack_len = 0;
    uint32_t ram_len = 0;
    uint32_t ram_crc = 0;
    uint32_t flags = 0;
    uint32_t original_sp;
    uint32_t total_len;
    uint32_t crc_offset;
    uint32_t i;

    if (frame_ptr >= stack_bottom && frame_ptr < stack_top) {
        uint32_t available = stack_top - frame_ptr;

        flags |= FLAG_STACK_VALID;
        if (DUMP_STACK_BYTES > available) {
            stack_len = available;
            flags |= FLAG_STACK_CLAMPED;
        } else {
            stack_len = DUMP_STACK_BYTES;
        }
    }

#if DUMP_RAM_BYTES > 0
    ram_len = DUMP_RAM_BYTES;
    ram_crc = crc32_ieee(key_ram, ram_len);
    flags |= FLAG_RAM_VALID;
#endif

    original_sp = frame_ptr + 32u;
    if (frame->xpsr & (1u << 9)) {
        original_sp += 4u;
    }

    for (i = 0; i < sizeof(dump_buf); ++i) {
        dump_buf[i] = 0;
    }

    dump_buf[0] = 'F';
    dump_buf[1] = 'W';
    dump_buf[2] = 'P';
    dump_buf[3] = '5';
    write_u16(dump_buf + 4, 1);
    write_u16(dump_buf + 6, HEADER_LEN);
    write_u32(dump_buf + 12, flags);
    write_u32(dump_buf + 16, handler_xpsr & 0x1FFu);
    write_u32(dump_buf + 20, exc_return);
    write_u32(dump_buf + 24, frame_ptr);
    write_u32(dump_buf + 28, frame_ptr);
    write_u32(dump_buf + 32, stack_len);
    write_u32(dump_buf + 36, (uint32_t)key_ram);
    write_u32(dump_buf + 40, ram_len);
    write_u32(dump_buf + 44, ram_crc);
    write_u32(dump_buf + 48, 0x46570001u);
    write_u16(dump_buf + 52, REGS_OFFSET);
    write_u16(dump_buf + 54, REGS_LEN);
    write_u32(dump_buf + 56, stack_bottom);
    write_u32(dump_buf + 60, stack_top);

    write_u32(dump_buf + REGS_OFFSET + 0x00, frame->r0);
    write_u32(dump_buf + REGS_OFFSET + 0x04, frame->r1);
    write_u32(dump_buf + REGS_OFFSET + 0x08, frame->r2);
    write_u32(dump_buf + REGS_OFFSET + 0x0C, frame->r3);
    write_u32(dump_buf + REGS_OFFSET + 0x10, frame->r12);
    write_u32(dump_buf + REGS_OFFSET + 0x14, original_sp);
    write_u32(dump_buf + REGS_OFFSET + 0x18, frame->lr);
    write_u32(dump_buf + REGS_OFFSET + 0x1C, frame->pc);
    write_u32(dump_buf + REGS_OFFSET + 0x20, frame->xpsr);
    write_u32(dump_buf + REGS_OFFSET + 0x24, handler_msp);
    write_u32(dump_buf + REGS_OFFSET + 0x28, read_psp());
    write_u32(dump_buf + REGS_OFFSET + 0x2C, SCB_CFSR);
    write_u32(dump_buf + REGS_OFFSET + 0x30, SCB_HFSR);
    write_u32(dump_buf + REGS_OFFSET + 0x34, SCB_MMFAR);
    write_u32(dump_buf + REGS_OFFSET + 0x38, SCB_BFAR);
    write_u32(dump_buf + REGS_OFFSET + 0x3C, SCB_SHCSR);

    for (i = 0; i < stack_len; ++i) {
        dump_buf[DATA_OFFSET + i] = ((const uint8_t *)(uintptr_t)frame_ptr)[i];
    }
    for (i = 0; i < ram_len; ++i) {
        dump_buf[DATA_OFFSET + stack_len + i] = key_ram[i];
    }

    crc_offset = DATA_OFFSET + stack_len + ram_len;
    total_len = crc_offset + TRAILER_LEN;
    write_u32(dump_buf + 8, total_len);
    write_u32(dump_buf + crc_offset, crc32_ieee(dump_buf, crc_offset));
    dump_buf[crc_offset + 4] = 'E';
    dump_buf[crc_offset + 5] = 'N';
    dump_buf[crc_offset + 6] = 'D';
    dump_buf[crc_offset + 7] = '5';

    uart_puts("\n----- FWP5 COREDUMP -----\n");
    print_u32("EVENT_ID=", handler_xpsr & 0x1FFu);
    print_u32("EXC_RETURN=", exc_return);
    print_u32("FRAME_PTR=", frame_ptr);
    print_u32("ORIGINAL_SP=", original_sp);
    print_u32("STACK_BOTTOM=", stack_bottom);
    print_u32("STACK_TOP=", stack_top);
    print_u32("STACK_LEN=", stack_len);
    print_u32("RAM_LEN=", ram_len);
    print_u32("RAM_CRC32=", ram_crc);
    print_u32("DUMP_TOTAL=", total_len);
    uart_puts("FWP5_DUMP ");
    for (i = 0; i < total_len; ++i) {
        static const char digits[] = "0123456789ABCDEF";
        uart_putc(digits[dump_buf[i] >> 4]);
        uart_putc(digits[dump_buf[i] & 0x0Fu]);
    }
    uart_puts("\nFWP5_DONE\n");

    for (;;) {
        __asm volatile("wfi");
    }
}

int main(void)
{
    uint32_t psp_top;
    uint32_t i;

    uart_init();
    for (i = 0; i < KEY_RAM_LEN; ++i) {
        key_ram[i] = (uint8_t)(0x80u + i);
    }

    SCB_SHCSR |= (1u << 18);
    __asm volatile("dsb\nisb");

    uart_puts("\n=== FWP-05 minimal coredump ===\n");
    print_u32("CONFIG_STACK_BYTES=", DUMP_STACK_BYTES);
    print_u32("CONFIG_RAM_BYTES=", DUMP_RAM_BYTES);
    print_u32("TASK_STACK_BOTTOM=", (uint32_t)task_stack);
    print_u32("TASK_STACK_TOP=", (uint32_t)(task_stack + TASK_STACK_WORDS));
    print_u32("KEY_RAM_ADDR=", (uint32_t)key_ram);

    psp_top = (uint32_t)(task_stack + TASK_STACK_WORDS);
    __asm volatile(
        "msr psp, %0\n"
        "movs r1, #2\n"
        "msr control, r1\n"
        "isb\n"
        :
        : "r"(psp_top)
        : "r1", "memory");

    uart_puts("ABOUT_TO_FAULT\n");
    stack_stage_a();
    uart_puts("UNEXPECTED_RETURN\n");
    for (;;) {
    }
}
