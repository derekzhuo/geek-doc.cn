#include <stdio.h>

#define STEPS 6
#define FAULT_STEP 3

/* 唯一除零点：带 --fault 参数时 step==3 的分母为 0，其余轮次正常。
   在 -O0 下，断点停在这一行表示「即将执行除法」，此时可直接观察 denominator。 */
__attribute__((noinline)) static int divide_at(int step, int numerator, int fault_enabled)
{
    int denominator = (fault_enabled && step == FAULT_STEP) ? 0 : step + 1;
    int quotient = numerator / denominator;
    return quotient;
}

/* 每轮都会经过的观察点，用来对照 tbreak 只停一次与普通 break 停六次。 */
__attribute__((noinline)) static int visit(int step, int fault_enabled)
{
    int numerator = 100 + step;
    printf("VISIT step=%d numerator=%d\n", step, numerator);
    return divide_at(step, numerator, fault_enabled);
}

int main(int argc, char **argv)
{
    (void)argv;
    int fault_enabled = (argc > 1);
    setbuf(stdout, NULL);
    printf("TB_START steps=%d fault_arg=%d\n", STEPS, fault_enabled);
    for (int step = 0; step < STEPS; ++step) {
        int q = visit(step, fault_enabled);
        printf("RESULT step=%d q=%d\n", step, q);
    }
    printf("TB_DONE steps=%d\n", STEPS);
    return 0;
}
