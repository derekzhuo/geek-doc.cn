#include <stdio.h>

#if defined(__GNUC__) || defined(__clang__)
#define NOINLINE __attribute__((noinline))
#else
#define NOINLINE
#endif

static NOINLINE int leaf_probe(int token)
{
    int local = token + 7;
    int saved = token * 3;
    volatile int observed = local + saved;

    printf("LEAF token=%d local=%d saved=%d observed=%d\n",
           token, local, saved, observed);
    return observed;
}

static NOINLINE int caller_probe(int token)
{
    int caller_local = token + 5;
    int result = leaf_probe(token);

    printf("CALLER token=%d caller_local=%d result=%d\n",
           token, caller_local, result);
    return result + caller_local;
}

int main(void)
{
    int answer;

    setbuf(stdout, NULL);
    answer = caller_probe(42);
    printf("REGISTERS_RESULT answer=%d\n", answer);
    return answer == 222 ? 0 : 1;
}
