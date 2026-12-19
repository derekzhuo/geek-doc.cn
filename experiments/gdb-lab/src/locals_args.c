#include <stdio.h>

#if defined(__GNUC__) || defined(__clang__)
#define NOINLINE __attribute__((noinline))
#else
#define NOINLINE
#endif

static int module_total;

static NOINLINE int inspect_frame(int token, int bias)
{
    int local_sum = token + bias;
    volatile int observed = local_sum * 2;
    int result;

    {
        int block_value = token + 1000;

        printf("BLOCK_ARGS token=%d bias=%d local_sum=%d observed=%d block=%d\n",
               token, bias, local_sum, observed, block_value);
        result = block_value + observed;
    }

    printf("LOCALS_OBSERVE token=%d bias=%d local_sum=%d observed=%d result=%d\n",
           token, bias, local_sum, observed, result);
    module_total += result;
    return result;
}

static NOINLINE int middle_frame(int token)
{
    int middle_local = token + 5;
    int result = inspect_frame(73, middle_local);

    printf("MIDDLE token=%d middle_local=%d result=%d\n",
           token, middle_local, result);
    return result + middle_local;
}

int main(void)
{
    int main_local = 7;
    int answer;
    int total;

    setbuf(stdout, NULL);
    answer = middle_frame(42);
    total = answer + main_local;
    printf("LOCALS_RESULT answer=%d total=%d module_total=%d\n",
           answer, total, module_total);
    return total == 1367 && module_total == 1313 ? 0 : 1;
}
