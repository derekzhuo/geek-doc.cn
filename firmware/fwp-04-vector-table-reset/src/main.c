#include <stdint.h>
#include "uart.h"

extern uint32_t _sdata;
extern uint32_t _edata;
extern uint32_t _sidata;
extern uint32_t _sbss;
extern uint32_t _ebss;
extern uint32_t _estack;

volatile uint32_t data_a = 0x12345678u;
volatile uint32_t data_b = 0x9abcdef0u;
volatile uint32_t data_c = 0x0fedcba9u;

volatile uint32_t bss_a;
volatile uint32_t bss_array[3];

#define SCB_VTOR (*(volatile uint32_t *)0xE000ED08u)
#define VECTOR_WORD(n) (*(volatile uint32_t *)(0x00000000u + ((uint32_t)(n) * 4u)))

static uint32_t read_msp(void)
{
    uint32_t value;
    __asm__ volatile("mrs %0, msp" : "=r"(value));
    return value;
}

static void print_value(const char *name, uint32_t value)
{
    uart_puts(name);
    uart_puts("=0x");
    uart_put_hex32(value);
    uart_puts("\n");
}

int main(void)
{
    uint32_t data_bad = 0;
    uint32_t bss_bad = 0;
    uint32_t i;

    uart_puts("\nFWP04 vector/reset entry lab\n");
    uart_puts("VARIANT=" VARIANT_NAME "\n");
    print_value("VECTOR[0]_INITIAL_SP", VECTOR_WORD(0));
    print_value("VECTOR[1]_RESET_ENTRY", VECTOR_WORD(1));
    print_value("SCB_VTOR", SCB_VTOR);
    print_value("MSP_AT_MAIN", read_msp());

    print_value("SYM_sdata", (uint32_t)(uintptr_t)&_sdata);
    print_value("SYM_edata", (uint32_t)(uintptr_t)&_edata);
    print_value("SYM_sidata", (uint32_t)(uintptr_t)&_sidata);
    print_value("SYM_sbss", (uint32_t)(uintptr_t)&_sbss);
    print_value("SYM_ebss", (uint32_t)(uintptr_t)&_ebss);
    print_value("SYM_estack", (uint32_t)(uintptr_t)&_estack);

    print_value("DATA_a", data_a);
    print_value("DATA_b", data_b);
    print_value("DATA_c", data_c);
    print_value("BSS_a", bss_a);
    for (i = 0; i < 3; ++i) {
        char name[16] = "BSS_array[0]";
        name[10] = (char)('0' + i);
        print_value(name, bss_array[i]);
    }

    if (data_a != 0x12345678u) {
        ++data_bad;
    }
    if (data_b != 0x9abcdef0u) {
        ++data_bad;
    }
    if (data_c != 0x0fedcba9u) {
        ++data_bad;
    }
    if (bss_a != 0u) {
        ++bss_bad;
    }
    for (i = 0; i < 3; ++i) {
        if (bss_array[i] != 0u) {
            ++bss_bad;
        }
    }

    print_value("CHECK_DATA_BAD_WORDS", data_bad);
    print_value("CHECK_BSS_BAD_WORDS", bss_bad);
    if (data_bad == 0u) {
        uart_puts("CHECK_DATA=PASS\n");
    } else {
        uart_puts("CHECK_DATA=FAIL\n");
    }
    if (bss_bad == 0u) {
        uart_puts("CHECK_BSS=PASS\n");
    } else {
        uart_puts("CHECK_BSS=FAIL\n");
    }
    if ((data_bad == 0u) && (bss_bad == 0u)) {
        uart_puts("INIT_RESULT=PASS\n");
    } else {
        uart_puts("INIT_RESULT=FAIL\n");
    }
    uart_puts("RUN_DONE\n");

    for (;;) {
    }
}
