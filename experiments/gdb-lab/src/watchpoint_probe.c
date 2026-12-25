/*
 * watchpoint_probe.c —— GDB 观察点实验样本（watch / rwatch / awatch）
 *
 * 编译：gcc -g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer
 * 用法：./watchpoint_probe [counter|scope|rw|big|wide]
 *
 * 模式说明：
 *   counter  多个函数依次改写全局 g_counter，并穿插只读访问，用来定位「谁改了变量」
 *   scope    局部变量进出作用域，检查观察点随符号失效的行为
 *   rw       一次写、一次读的固定序列，用来对比 watch / rwatch / awatch 的触发面
 *   big      16 字节 volatile 数组，检查超过硬件调试寄存器宽度时的观察点实现
 *   wide     4 个独立全局量，加上第 5 个，检查 x86-64 硬件观察点槽位上限
 */
#include <stdio.h>
#include <stdint.h>
#include <string.h>

volatile int g_counter = 0;
volatile int g_probe = 0;
volatile int g_slot0 = 0;
volatile int g_slot1 = 0;
volatile int g_slot2 = 0;
volatile int g_slot3 = 0;
volatile int g_slot4 = 0;
volatile unsigned char g_big[16] = {0};

static int sink = 0;

__attribute__((noinline)) static void bump_a(int delta)
{
    g_counter += delta;                 /* 写入者 A：读改写，编译为 load + store */
}

__attribute__((noinline)) static void bump_b(int delta)
{
    g_counter = g_counter * 2 + delta;  /* 写入者 B：先读后写 */
}

__attribute__((noinline)) static void bump_c(int delta)
{
    g_counter -= delta;                 /* 写入者 C：读改写 */
}

__attribute__((noinline)) static int peek_counter(void)
{
    return g_counter;                   /* 只读，不写 g_counter */
}

__attribute__((noinline)) static void inner_scope(void)
{
    volatile int local = 100;
    local = 101;
    local = 102;
    sink += local;
}

__attribute__((noinline)) static void rw_sequence(void)
{
    g_probe = 11;    /* W1 */
    sink = g_probe;  /* R1 */
    g_probe = 22;    /* W2 */
    sink += g_probe; /* R2 */
    g_probe = 33;    /* W3 */
    sink += g_probe; /* R3 */
}

__attribute__((noinline)) static void write_all_slots(void)
{
    g_slot0 = 1;
    g_slot1 = 2;
    g_slot2 = 3;
    g_slot3 = 4;
    g_slot4 = 5;
}

int main(int argc, char **argv)
{
    const char *mode = argc > 1 ? argv[1] : "counter";

    if (strcmp(mode, "counter") == 0) {
        bump_a(3);
        sink += peek_counter();
        bump_b(2);
        sink += peek_counter();
        bump_c(1);
        printf("COUNTER_FINAL=%d SINK=%d\n", g_counter, sink);
    } else if (strcmp(mode, "scope") == 0) {
        inner_scope();
        printf("SCOPE_DONE sink=%d\n", sink);
    } else if (strcmp(mode, "rw") == 0) {
        rw_sequence();
        printf("RW_FINAL=%d SINK=%d\n", g_probe, sink);
    } else if (strcmp(mode, "big") == 0) {
        g_big[0] = 7;
        g_big[15] = 9;
        printf("BIG_FINAL=%d,%d\n", g_big[0], g_big[15]);
    } else if (strcmp(mode, "wide") == 0) {
        write_all_slots();
        printf("WIDE_FINAL=%d,%d,%d,%d,%d\n",
               g_slot0, g_slot1, g_slot2, g_slot3, g_slot4);
    } else {
        printf("UNKNOWN_MODE=%s\n", mode);
    }
    return 0;
}
