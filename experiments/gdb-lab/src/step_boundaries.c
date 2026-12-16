#include <stdio.h>

static int enter_value(int input)
{
    int adjusted = input + 5;

    printf("STEP_ENTER input=%d adjusted=%d\n", input, adjusted);
    return adjusted;
}

static int sum_loop(int limit)
{
    int total = 0;

    for (int i = 0; i < limit; ++i) {
        total += i;
        printf("STEP_LOOP i=%d total=%d\n", i, total);
    }
    printf("STEP_LOOP_DONE limit=%d total=%d\n", limit, total);
    return total;
}

static int run_case(int input)
{
    int local = input * 2;
    int value;
    int after = 0;

    value = enter_value(input);
    local += value;
    after = local + 1;
    printf("STEP_CASE input=%d value=%d local=%d after=%d\n",
           input, value, local, after);
    return after;
}

int main(void)
{
    int input = 10;
    int result;
    int loop_total;

    setbuf(stdout, NULL);
    result = run_case(input);
    loop_total = sum_loop(3);
    printf("STEP_MAIN result=%d loop_total=%d\n", result, loop_total);
    return result == 36 && loop_total == 3 ? 0 : 1;
}
