#include <stdint.h>

#define UART0_DR    (*(volatile uint32_t *)0x4000C000u)
#define UART0_FR    (*(volatile uint32_t *)0x4000C018u)
#define UART0_CTL   (*(volatile uint32_t *)0x4000C030u)
#define RCGC1       (*(volatile uint32_t *)0x400FE104u)

#define SCB_SHCSR   (*(volatile uint32_t *)0xE000ED24u)
#define SCB_CCR     (*(volatile uint32_t *)0xE000ED14u)
#define SCB_CFSR    (*(volatile uint32_t *)0xE000ED28u)
#define SCB_HFSR    (*(volatile uint32_t *)0xE000ED2Cu)
#define SCB_DFSR    (*(volatile uint32_t *)0xE000ED30u)
#define SCB_MMFAR   (*(volatile uint32_t *)0xE000ED34u)
#define SCB_BFAR    (*(volatile uint32_t *)0xE000ED38u)
#define SCB_MPU_TYPE (*(volatile uint32_t *)0xE000ED90u)
#define MPU_CTRL    (*(volatile uint32_t *)0xE000ED94u)
#define MPU_RNR     (*(volatile uint32_t *)0xE000ED98u)
#define MPU_RBAR    (*(volatile uint32_t *)0xE000ED9Cu)
#define MPU_RASR    (*(volatile uint32_t *)0xE000EDA0u)

#ifndef SCENARIO
#define SCENARIO 0
#endif

#ifndef ENABLE_BUSFAULT
#define ENABLE_BUSFAULT 1
#endif

#ifndef ENABLE_USAGEFAULT
#define ENABLE_USAGEFAULT 1
#endif

#ifndef ENABLE_MEMFAULT
#define ENABLE_MEMFAULT 0
#endif

#ifndef USE_PSP
#define USE_PSP 0
#endif

#ifndef FAULT_ADDR
#define FAULT_ADDR 0xDEADBEEF
#endif

#define FWP_STR_HELPER(x) #x
#define FWP_STR(x) FWP_STR_HELPER(x)
#define FAULT_ADDR_STR FWP_STR(FAULT_ADDR)

#define SCENARIO_BUS    0
#define SCENARIO_USAGE  1
#define SCENARIO_MPU    2

#if USE_PSP
static uint32_t psp_stack[256] __attribute__((aligned(8)));
#endif

static void uart_putc(char c)
{
    while (UART0_FR & (1u << 5)) {
    }
    UART0_DR = (uint32_t)(uint8_t)c;
}

static void puts(const char *s)
{
    while (*s != '\0') {
        if (*s == '\n') {
            uart_putc('\r');
        }
        uart_putc(*s++);
    }
}

static void put_hex(uint32_t value)
{
    static const char digits[] = "0123456789ABCDEF";
    int shift;

    puts("0x");
    for (shift = 28; shift >= 0; shift -= 4) {
        uart_putc(digits[(value >> shift) & 0xFu]);
    }
}

static void print_reg(const char *name, uint32_t value)
{
    puts(name);
    put_hex(value);
    puts("\n");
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

__attribute__((noinline, used)) static void trigger_data_read_fault(void)
{
    __asm volatile(
        "ldr r0, =0x11111111\n"
        "ldr r1, =0x22222222\n"
        "ldr r2, =0x33333333\n"
        "ldr r3, =0x44444444\n"
        "ldr r12, =(" FAULT_ADDR_STR ")\n"
        "fault_data_read:\n"
        "ldr r12, [r12]\n"
        :
        :
        : "r0", "r1", "r2", "r3", "r12", "memory");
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

void fault_entry_c(uint32_t *frame_words, uint32_t exc_return,
                   uint32_t handler_xpsr)
{
    exception_frame_t *frame = (exception_frame_t *)frame_words;
    uint32_t cfsr = SCB_CFSR;
    uint32_t hfsr = SCB_HFSR;

    puts("\n----- FAULT ENTRY -----\n");
    print_reg("EXC_RETURN=", exc_return);
    puts("FRAME_STACK=");
    puts((exc_return & (1u << 2)) ? "PSP\n" : "MSP\n");
    print_reg("FRAME_PTR=", (uint32_t)frame_words);
    print_reg("PSP=", read_psp());
    print_reg("HANDLER_XPSR=", handler_xpsr);
    print_reg("HANDLER_IPSR=", handler_xpsr & 0x1FFu);

    print_reg("FRAME_R0=", frame->r0);
    print_reg("FRAME_R1=", frame->r1);
    print_reg("FRAME_R2=", frame->r2);
    print_reg("FRAME_R3=", frame->r3);
    print_reg("FRAME_R12=", frame->r12);
    print_reg("FRAME_LR=", frame->lr);
    print_reg("FRAME_PC=", frame->pc);
    print_reg("FRAME_XPSR=", frame->xpsr);

    print_reg("SCB_CFSR=", cfsr);
    print_reg("SCB_HFSR=", hfsr);
    print_reg("SCB_DFSR=", SCB_DFSR);
    print_reg("SCB_BFAR=", SCB_BFAR);
    print_reg("SCB_MMFAR=", SCB_MMFAR);
    print_reg("SCB_SHCSR=", SCB_SHCSR);
    print_reg("SCB_CCR=", SCB_CCR);
    print_reg("MPU_TYPE=", SCB_MPU_TYPE);

    print_reg("CFSR_MMFSR=", cfsr & 0xFFu);
    print_reg("CFSR_BFSR=", (cfsr >> 8) & 0xFFu);
    print_reg("CFSR_UFSR=", (cfsr >> 16) & 0xFFFFu);

    puts("FWP_DONE\n");
    for (;;) {
        __asm volatile("wfi");
    }
}

#if SCENARIO == SCENARIO_MPU
static void mpu_deny_4k_region(uint32_t base)
{
    MPU_RNR = 0;
    MPU_RBAR = (base & 0xFFFFF000u) | (1u << 4);
    MPU_RASR = (1u << 0) | (11u << 1) | (1u << 28);
    MPU_CTRL = (1u << 0) | (1u << 2);
    __asm volatile("dsb\nisb");
}
#endif

int main(void)
{
    uint32_t shcsr;

    uart_init();

    puts("\n=== FWP-02 HardFault frame probe ===\n");
#if SCENARIO == SCENARIO_BUS
    puts("SCENARIO=invalid-read\n");
#elif SCENARIO == SCENARIO_USAGE
    puts("SCENARIO=usage-udf\n");
#elif SCENARIO == SCENARIO_MPU
    puts("SCENARIO=mpu-denied-read\n");
#else
#error "unknown scenario"
#endif
    print_reg("ENABLE_BUSFAULT=", ENABLE_BUSFAULT);
    print_reg("ENABLE_USAGEFAULT=", ENABLE_USAGEFAULT);
    print_reg("ENABLE_MEMFAULT=", ENABLE_MEMFAULT);
    print_reg("USE_PSP=", USE_PSP);

    shcsr = SCB_SHCSR;
    if (ENABLE_BUSFAULT) {
        shcsr |= (1u << 17);
    } else {
        shcsr &= ~(1u << 17);
    }
    if (ENABLE_USAGEFAULT) {
        shcsr |= (1u << 18);
    } else {
        shcsr &= ~(1u << 18);
    }
    if (ENABLE_MEMFAULT) {
        shcsr |= (1u << 16);
    } else {
        shcsr &= ~(1u << 16);
    }
    SCB_SHCSR = shcsr;
    __asm volatile("dsb\nisb");

    print_reg("SCB_SHCSR_AFTER=", SCB_SHCSR);
    print_reg("SCB_CCR=", SCB_CCR);

#if USE_PSP
    {
        uint32_t psp_top = (uint32_t)&psp_stack[256];
        __asm volatile(
            "msr psp, %0\n"
            "movs r1, #2\n"
            "msr control, r1\n"
            "isb\n"
            :
            : "r"(psp_top)
            : "r1", "memory");
        print_reg("THREAD_PSP_TOP=", psp_top);
        puts("THREAD_STACK=PSP\n");
    }
#endif

#if SCENARIO == SCENARIO_MPU
    mpu_deny_4k_region((uint32_t)FAULT_ADDR);
    print_reg("MPU_CTRL=", MPU_CTRL);
    print_reg("MPU_RNR=", MPU_RNR);
    print_reg("MPU_RBAR=", MPU_RBAR);
    print_reg("MPU_RASR=", MPU_RASR);
#endif

    print_reg("FAULT_ADDR=", (uint32_t)FAULT_ADDR);
    puts("ABOUT_TO_FAULT\n");
#if SCENARIO == SCENARIO_BUS
    trigger_data_read_fault();
#elif SCENARIO == SCENARIO_USAGE
    trigger_usage_fault();
#elif SCENARIO == SCENARIO_MPU
    trigger_data_read_fault();
#endif
    puts("UNEXPECTED_RETURN\n");
    for (;;) {
    }
}
