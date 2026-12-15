#define _POSIX_C_SOURCE 200809L

#include "big_o.h"

#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define ARRAY_LEN(a) (sizeof(a) / sizeof((a)[0]))

static const size_t SCALE_N[] = {
    1024, 2048, 4096, 8192, 16384, 32768, 65536,
    131072, 262144, 524288, 1048576, 2097152, 4194304, 8388608
};

static const size_t QUADRATIC_N[] = {
    128, 256, 512, 768, 1024, 1536, 2048, 3072, 4096
};

static uint64_t monotonic_ns(void)
{
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        fprintf(stderr, "clock_gettime failed: %s\n", strerror(errno));
        exit(1);
    }
    return (uint64_t)ts.tv_sec * UINT64_C(1000000000) + (uint64_t)ts.tv_nsec;
}

static int compare_double(const void *left, const void *right)
{
    double a = *(const double *)left;
    double b = *(const double *)right;
    return (a > b) - (a < b);
}

static uint64_t calibrate_repetitions(const workload *w, uint64_t target_ns)
{
    uint64_t repetitions = 1;
    uint64_t elapsed = 0;

    for (;;) {
        uint64_t start = monotonic_ns();
        (void)run_workload(w, repetitions);
        elapsed = monotonic_ns() - start;
        if (elapsed >= UINT64_C(5000000) || repetitions >= (UINT64_C(1) << 24)) {
            break;
        }
        repetitions *= 2;
    }

    if (elapsed == 0 || elapsed >= target_ns) {
        return repetitions;
    }

    long double scaled = (long double)repetitions * (long double)target_ns /
                         (long double)elapsed;
    uint64_t result = (uint64_t)(scaled + 0.999L);
    if (result < repetitions) {
        result = repetitions;
    }
    return result;
}

static int parse_u64(const char *text, uint64_t *value)
{
    char *end = NULL;
    unsigned long long parsed;
    errno = 0;
    if (text == NULL || *text == '\0') {
        return -1;
    }
    parsed = strtoull(text, &end, 10);
    if (errno != 0 || *end != '\0') {
        return -1;
    }
    *value = (uint64_t)parsed;
    return 0;
}

static void usage(const char *program)
{
    fprintf(stderr,
            "usage: %s [--rounds N] [--target-ms M] [--output PATH]\n"
            "       rounds must be at least 5; default target is 20 ms\n",
            program);
}

int main(int argc, char **argv)
{
    uint64_t rounds = 5;
    uint64_t target_ms = 20;
    const char *output_path = "results/measurements.csv";

    for (int i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "--rounds") == 0 && i + 1 < argc) {
            if (parse_u64(argv[++i], &rounds) != 0 || rounds < 5 || rounds > 101) {
                fprintf(stderr, "--rounds must be an integer from 5 to 101\n");
                return 2;
            }
        } else if (strcmp(argv[i], "--target-ms") == 0 && i + 1 < argc) {
            if (parse_u64(argv[++i], &target_ms) != 0 || target_ms < 5 ||
                target_ms > 1000) {
                fprintf(stderr, "--target-ms must be an integer from 5 to 1000\n");
                return 2;
            }
        } else if (strcmp(argv[i], "--output") == 0 && i + 1 < argc) {
            output_path = argv[++i];
        } else {
            usage(argv[0]);
            return 2;
        }
    }

    struct timespec resolution;
    if (clock_getres(CLOCK_MONOTONIC, &resolution) != 0) {
        fprintf(stderr, "clock_getres failed: %s\n", strerror(errno));
        return 1;
    }
    printf("TIMER clock_gettime=CLOCK_MONOTONIC reported_resolution_ns=%" PRIu64 "\n",
           (uint64_t)resolution.tv_sec * UINT64_C(1000000000) +
               (uint64_t)resolution.tv_nsec);

    FILE *csv = fopen(output_path, "w");
    if (csv == NULL) {
        fprintf(stderr, "cannot open %s: %s\n", output_path, strerror(errno));
        return 1;
    }

    fprintf(csv,
            "case,n,round,repetitions,timed_operations,work_per_operation,"
            "elapsed_ns,ns_per_operation,checksum\n");

    const case_id cases[] = {CASE_CONSTANT, CASE_BINARY, CASE_LINEAR, CASE_QUADRATIC};
    for (size_t c = 0; c < ARRAY_LEN(cases); ++c) {
        case_id id = cases[c];
        const size_t *scales = id == CASE_QUADRATIC ? QUADRATIC_N : SCALE_N;
        size_t scale_count = id == CASE_QUADRATIC
                                 ? ARRAY_LEN(QUADRATIC_N)
                                 : ARRAY_LEN(SCALE_N);

        for (size_t s = 0; s < scale_count; ++s) {
            size_t n = scales[s];
            workload w;
            if (workload_init(&w, id, n) != 0) {
                fprintf(stderr, "workload init failed: case=%s n=%zu\n",
                        case_name(id), n);
                fclose(csv);
                return 1;
            }

            uint64_t repetitions = calibrate_repetitions(&w, target_ms * UINT64_C(1000000));
            (void)run_workload(&w, repetitions);

            double *samples = malloc((size_t)rounds * sizeof(*samples));
            uint64_t first_checksum = 0;
            if (samples == NULL) {
                workload_free(&w);
                fclose(csv);
                return 1;
            }

            for (uint64_t round = 1; round <= rounds; ++round) {
                uint64_t start = monotonic_ns();
                uint64_t checksum = run_workload(&w, repetitions);
                uint64_t elapsed = monotonic_ns() - start;
                uint64_t operations = timed_operations(&w, repetitions);
                double ns_per_operation = (double)elapsed / (double)operations;

                if (round == 1) {
                    first_checksum = checksum;
                } else if (checksum != first_checksum) {
                    fprintf(stderr,
                            "checksum mismatch: case=%s n=%zu round=%" PRIu64 "\n",
                            case_name(id), n, round);
                    free(samples);
                    workload_free(&w);
                    fclose(csv);
                    return 1;
                }

                samples[round - 1] = ns_per_operation;
                fprintf(csv,
                        "%s,%zu,%" PRIu64 ",%" PRIu64 ",%" PRIu64 ",%" PRIu64
                        ",%" PRIu64 ",%.6f,%" PRIu64 "\n",
                        case_name(id), n, round, repetitions, operations,
                        work_per_operation(&w), elapsed, ns_per_operation,
                        checksum);
                fflush(csv);
            }

            double sorted[101];
            memcpy(sorted, samples, (size_t)rounds * sizeof(*sorted));
            qsort(sorted, (size_t)rounds, sizeof(sorted[0]), compare_double);
            double median = sorted[rounds / 2];
            if (rounds % 2 == 0) {
                median = (sorted[rounds / 2 - 1] + sorted[rounds / 2]) / 2.0;
            }

            printf("SUMMARY case=%s n=%zu rounds=%" PRIu64
                   " repetitions=%" PRIu64 " min_ns_per_%s=%.3f"
                   " median_ns_per_%s=%.3f max_ns_per_%s=%.3f work_per_op=%" PRIu64 "\n",
                   case_name(id), n, rounds, repetitions, case_unit(id), sorted[0],
                   case_unit(id), median, case_unit(id), sorted[rounds - 1],
                   work_per_operation(&w));

            free(samples);
            workload_free(&w);
        }
    }

    if (fclose(csv) != 0) {
        fprintf(stderr, "failed to close %s\n", output_path);
        return 1;
    }
    printf("CSV_WRITTEN path=%s rounds_per_point=%" PRIu64 "\n", output_path, rounds);
    return 0;
}
