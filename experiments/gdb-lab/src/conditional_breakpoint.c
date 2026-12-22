#include <stdio.h>
#include <stdlib.h>

static int gdb_eval_calls;

__attribute__((used, noinline)) static int eval_probe(int i)
{
    ++gdb_eval_calls;
    return i;
}

__attribute__((noinline)) static int observe(int i)
{
    int value = i * 3;

    return value + 1;
}

int main(int argc, char **argv)
{
    int iterations = argc > 1 ? atoi(argv[1]) : 8;
    int caller_only = 41;
    long total = 0;

    if (iterations < 0) {
        return 2;
    }

    setbuf(stdout, NULL);
    for (int iteration = 0; iteration < iterations; ++iteration) {
        total += observe(iteration);
    }

    printf("CONDITION_DONE iterations=%d total=%ld gdb_eval_calls=%d caller_only=%d\n",
           iterations, total, gdb_eval_calls, caller_only);
    long expected = 3L * iterations * (iterations - 1) / 2 + iterations;

    return total == expected ? 0 : 1;
}
