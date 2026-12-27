/*
 * watchpoint_scope.c —— GDB 观察点作用域与地址生命周期实验样本（GDB-030）
 *
 * 编译：gcc -g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer
 * 用法：./watchpoint_scope [scope|slots]
 *
 * 模式说明：
 *   scope  inner_scope 改写局部 local 后返回，reuse_stack 在同一栈槽改写 other，
 *          pointer_scope 通过局部指针 p 改写全局 g_target，最后 final_mark 收尾，
 *          用来对比表达式观察点（随作用域删除）与 -location 观察点（地址常驻）
 *   slots  slot_owner 的三个局部量被 -location 观察点盯住后函数返回，
 *          再写 g_slot[0..3]，用来验证陈旧地址观察点仍占硬件槽位
 */
#include <stdio.h>
#include <string.h>

volatile int g_target = 0;
volatile int g_slot[4] = {0};
static int sink = 0;

__attribute__((noinline)) static void inner_scope(void)
{
    volatile int local = 100;
    local = 101;
    local = 102;
    sink += local;
}

__attribute__((noinline)) static void reuse_stack(void)
{
    volatile int other = 200;
    other = 201;
    other = 202;
    sink += other;
}

__attribute__((noinline)) static void pointer_scope(void)
{
    volatile int *p = &g_target;
    *p = 10;
    *p = 20;
    g_target = 30;
}

__attribute__((noinline)) static void final_mark(void)
{
    sink += 1;
}

__attribute__((noinline)) static void slot_owner(void)
{
    volatile int hole_a;
    volatile int hole_b;
    volatile int hole_c;
    hole_a = 1;
    hole_b = 2;
    hole_c = 3;
    sink += hole_a + hole_b + hole_c;
}

__attribute__((noinline)) static void write_slots(void)
{
    g_slot[0] = 1;
    g_slot[1] = 2;
    g_slot[2] = 3;
    g_slot[3] = 4;
}

int main(int argc, char **argv)
{
    const char *mode = argc > 1 ? argv[1] : "scope";

    if (strcmp(mode, "slots") == 0) {
        slot_owner();
        write_slots();
        printf("SLOTS_DONE sink=%d g=%d,%d,%d,%d\n",
               sink, g_slot[0], g_slot[1], g_slot[2], g_slot[3]);
    } else {
        inner_scope();
        reuse_stack();
        pointer_scope();
        final_mark();
        printf("SCOPE_DONE sink=%d g_target=%d\n", sink, g_target);
    }
    return 0;
}
