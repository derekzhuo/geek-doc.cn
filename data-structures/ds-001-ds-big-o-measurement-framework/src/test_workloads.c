#include "big_o.h"

#include <stdio.h>

#define CHECK(condition)                                                        \
    do {                                                                        \
        if (!(condition)) {                                                     \
            fprintf(stderr, "CHECK failed at line %d: %s\n", __LINE__,          \
                    #condition);                                                \
            return 1;                                                           \
        }                                                                       \
    } while (0)

static int test_binary_search(void)
{
    uint32_t data[32];
    for (size_t i = 0; i < 32; ++i) {
        data[i] = (uint32_t)(2 * i);
    }

    for (uint32_t key = 0; key <= 66; ++key) {
        size_t expected = 0;
        while (expected < 32 && data[expected] < key) {
            ++expected;
        }
        CHECK(lower_bound_binary(data, 32, key) == expected);
    }

    const size_t sizes[] = {1, 2, 3, 7, 16};
    for (size_t s = 0; s < sizeof(sizes) / sizeof(sizes[0]); ++s) {
        size_t n = sizes[s];
        for (uint32_t key = 0; key <= 2 * n + 2; ++key) {
            size_t expected = 0;
            while (expected < n && data[expected] < key) {
                ++expected;
            }
            CHECK(lower_bound_binary(data, n, key) == expected);
        }
    }
    return 0;
}

static int test_deterministic_workloads(void)
{
    const case_id ids[] = {CASE_CONSTANT, CASE_BINARY, CASE_LINEAR, CASE_QUADRATIC};

    for (size_t c = 0; c < sizeof(ids) / sizeof(ids[0]); ++c) {
        workload w;
        CHECK(workload_init(&w, ids[c], 64) == 0);
        uint64_t first = run_workload(&w, 2);
        uint64_t second = run_workload(&w, 2);
        CHECK(first == second);
        CHECK(first != 0);
        CHECK(timed_operations(&w, 2) > 0);
        workload_free(&w);
    }

    workload w;
    CHECK(workload_init(&w, CASE_LINEAR, 64) == 0);
    CHECK(run_workload(&w, 1) == 4032);
    CHECK(work_per_operation(&w) == 64);
    workload_free(&w);

    CHECK(workload_init(&w, CASE_CONSTANT, 63) != 0);
    return 0;
}

int main(void)
{
    CHECK(test_binary_search() == 0);
    CHECK(test_deterministic_workloads() == 0);
    puts("test_workloads: all checks passed");
    return 0;
}
