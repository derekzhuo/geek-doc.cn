#define _POSIX_C_SOURCE 200809L

#include "faults.h"

#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static uint64_t value_at(size_t i) {
    return (uint64_t)i * UINT64_C(11400714819323198485);
}

static int run_workload(DArray *a, size_t n, uint64_t *checksum) {
    array_init(a);
    uint64_t sum = 0;
    for (size_t i = 0; i < n; ++i) {
        if (!array_push(a, value_at(i))) {
            fprintf(stderr, "push failed at %zu\n", i);
            return 0;
        }
    }
    for (size_t i = 0; i < n; ++i) {
        sum ^= array_get(a, i);
    }
    *checksum = sum;
    return 1;
}

static uint64_t elapsed_ns(struct timespec start, struct timespec end) {
    return (uint64_t)(end.tv_sec - start.tv_sec) * UINT64_C(1000000000) +
           (uint64_t)(end.tv_nsec - start.tv_nsec);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr,
                "usage: %s bench N | fault N "
                "[none|overflow|uaf|leak|fixed-overflow|fixed-uaf|fixed-leak]\n",
                argv[0]);
        return 2;
    }

    char *end = NULL;
    unsigned long long parsed = strtoull(argv[2], &end, 10);
    if (end == argv[2] || *end != '\0' || parsed == 0 || parsed > 5000000ULL) {
        fprintf(stderr, "N must be in 1..5000000\n");
        return 2;
    }
    size_t n = (size_t)parsed;

    if (strcmp(argv[1], "bench") == 0 && argc == 3) {
        DArray a;
        uint64_t checksum = 0;
        struct timespec start;
        struct timespec finish;
        clock_gettime(CLOCK_MONOTONIC, &start);
        if (!run_workload(&a, n, &checksum)) {
            return 1;
        }
        clock_gettime(CLOCK_MONOTONIC, &finish);
        size_t len = a.len;
        size_t cap = a.cap;
        array_free(&a);
        printf("BENCH n=%zu elapsed_ns=%" PRIu64
               " checksum=%016" PRIx64 " len=%zu cap=%zu\n",
               n, elapsed_ns(start, finish), checksum, len, cap);
        return 0;
    }

    if (strcmp(argv[1], "fault") == 0 && argc == 4) {
        DArray a;
        uint64_t checksum = 0;
        if (!run_workload(&a, n, &checksum)) {
            return 1;
        }
        printf("WORKLOAD_DONE n=%zu checksum=%016" PRIx64
               " len=%zu cap=%zu\n", n, checksum, a.len, a.cap);
        fflush(stdout);
        int rc = inject_fault(&a, argv[3], &checksum);
        if (rc == 0) {
            printf("FAULT_RUN_COMPLETE mode=%s checksum=%016" PRIx64 "\n",
                   argv[3], checksum);
        }
        return rc;
    }

    fprintf(stderr, "invalid arguments\n");
    return 2;
}
