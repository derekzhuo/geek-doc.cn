#include "cache_locality.h"

#include <stdio.h>
#include <stdlib.h>

#define CHECK(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "FAIL line=%d: %s\n", __LINE__, #condition); \
        return 1; \
    } \
} while (0)

static int check_mode(benchmark_mode mode, size_t n)
{
    workload w;
    if (!workload_build(&w, mode, n, UINT64_C(20261216))) {
        fprintf(stderr, "build failed mode=%s n=%zu\n", mode_name(mode), n);
        return 1;
    }
    if (!workload_validate(&w)) {
        fprintf(stderr, "validation failed mode=%s n=%zu\n", mode_name(mode), n);
        workload_free(&w);
        return 1;
    }
    if (traverse_once(&w) != expected_checksum(n)) {
        fprintf(stderr, "checksum failed mode=%s n=%zu\n", mode_name(mode), n);
        workload_free(&w);
        return 1;
    }
    workload_free(&w);
    return 0;
}

static int same_seed_reproducible(void)
{
    size_t first[128];
    size_t second[128];
    size_t changed = 0;
    size_t i;

    for (i = 0; i < 128; ++i) {
        first[i] = i;
        second[i] = i;
    }
    deterministic_permutation(first, 128, 7);
    deterministic_permutation(second, 128, 7);
    for (i = 0; i < 128; ++i) {
        CHECK(first[i] == second[i]);
    }
    deterministic_permutation(second, 128, 8);
    for (i = 0; i < 128; ++i) {
        if (first[i] != second[i]) {
            ++changed;
        }
    }
    CHECK(changed > 100);
    return 0;
}

int main(void)
{
    const size_t sizes[] = {1, 2, 17, 1000};
    const benchmark_mode modes[] = {
        MODE_ARRAY, MODE_HEAP, MODE_POOL, MODE_SHUFFLED
    };
    size_t i;
    size_t j;

    CHECK(expected_checksum(1) == 1);
    CHECK(expected_checksum(100) == 5050);
    for (i = 0; i < sizeof(sizes) / sizeof(sizes[0]); ++i) {
        for (j = 0; j < sizeof(modes) / sizeof(modes[0]); ++j) {
            if (check_mode(modes[j], sizes[i]) != 0) {
                return 1;
            }
        }
    }
    if (same_seed_reproducible() != 0) {
        return 1;
    }
    puts("PASS: 4 modes x 4 sizes, values, links, pool adjacency and checksums");
    puts("PASS: shuffled allocation order is reproducible for a fixed seed");
    return 0;
}
