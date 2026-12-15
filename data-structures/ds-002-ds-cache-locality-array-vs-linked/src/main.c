#define _POSIX_C_SOURCE 200809L

#include "cache_locality.h"

#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define TARGET_NS UINT64_C(20000000)
#define CALIBRATION_FLOOR_NS UINT64_C(5000000)
#define MAX_REPETITIONS 1048576U

static uint64_t monotonic_ns(void)
{
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        perror("clock_gettime");
        exit(2);
    }
    return (uint64_t)ts.tv_sec * UINT64_C(1000000000) + (uint64_t)ts.tv_nsec;
}

static uint64_t repeat_traversals(const workload *w, uint64_t repetitions)
{
    uint64_t sum = 0;
    uint64_t i;
    for (i = 0; i < repetitions; ++i) {
        sum += traverse_once(w);
    }
    return sum;
}

static int compare_double(const void *left, const void *right)
{
    double a = *(const double *)left;
    double b = *(const double *)right;
    return (a > b) - (a < b);
}

static size_t parse_size(const char *text, const char *name)
{
    char *end = NULL;
    unsigned long long value;
    if (text == NULL || *text == '\0') {
        fprintf(stderr, "missing value for %s\n", name);
        exit(2);
    }
    value = strtoull(text, &end, 10);
    if (*end != '\0' || value == 0 || value > 100000000ULL) {
        fprintf(stderr, "%s must be an integer from 1 to 100000000\n", name);
        exit(2);
    }
    return (size_t)value;
}

static void usage(const char *program)
{
    fprintf(stderr,
            "usage: %s --mode array|heap|pool|shuffled --n ELEMENTS "
            "--output FILE [--rounds 5] [--seed 20261216]\n",
            program);
}

int main(int argc, char **argv)
{
    benchmark_mode mode = MODE_ARRAY;
    size_t n = 0;
    int rounds = 5;
    uint64_t seed = UINT64_C(20261216);
    const char *output = NULL;
    workload w;
    uint64_t repetitions = 1;
    uint64_t elapsed;
    uint64_t expected_per_pass;
    uint64_t expected_total;
    double *samples;
    FILE *csv;
    int round_index;
    int i;

    for (i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "--mode") == 0 && i + 1 < argc) {
            if (!parse_mode(argv[++i], &mode)) {
                usage(argv[0]);
                return 2;
            }
        } else if (strcmp(argv[i], "--n") == 0 && i + 1 < argc) {
            n = parse_size(argv[++i], "--n");
        } else if (strcmp(argv[i], "--output") == 0 && i + 1 < argc) {
            output = argv[++i];
        } else if (strcmp(argv[i], "--rounds") == 0 && i + 1 < argc) {
            char *end = NULL;
            long parsed;
            parsed = strtol(argv[++i], &end, 10);
            if (*end != '\0' || parsed < 5 || parsed > 100) {
                fprintf(stderr, "--rounds must be from 5 to 100\n");
                return 2;
            }
            rounds = (int)parsed;
        } else if (strcmp(argv[i], "--seed") == 0 && i + 1 < argc) {
            char *end = NULL;
            seed = strtoull(argv[++i], &end, 10);
            if (*end != '\0') {
                fprintf(stderr, "invalid --seed\n");
                return 2;
            }
        } else {
            usage(argv[0]);
            return 2;
        }
    }
    if (n == 0 || output == NULL) {
        usage(argv[0]);
        return 2;
    }

    {
        struct timespec resolution;
        if (clock_getres(CLOCK_MONOTONIC, &resolution) == 0) {
            printf("CLOCK_RESOLUTION_NS=%lld\n",
                   (long long)resolution.tv_sec * 1000000000LL +
                   (long long)resolution.tv_nsec);
        }
    }

    if (!workload_build(&w, mode, n, seed)) {
        fprintf(stderr, "failed to build workload %s n=%zu\n", mode_name(mode), n);
        workload_free(&w);
        return 1;
    }
    if (!workload_validate(&w)) {
        fprintf(stderr, "workload validation failed %s n=%zu\n", mode_name(mode), n);
        workload_free(&w);
        return 1;
    }

    expected_per_pass = expected_checksum(n);
    printf("MEMORY mode=%s n=%zu value_bytes=8 node_size=%zu pointer_size=%zu "
           "requested_bytes=%zu usable_bytes=%zu rss_kib=%zu\n",
           mode_name(mode), n, sizeof(node), sizeof(void *),
           w.requested_bytes, w.usable_bytes, process_rss_kib());
    {
        layout_stats layout = measure_layout(&w);
        printf("LAYOUT mode=%s n=%zu forward_edges=%zu backward_edges=%zu "
               "first_distance_bytes=%" PRIuPTR " same_first_distance_edges=%zu "
               "mean_distance_bytes=%.3f\n",
               mode_name(mode), n, layout.forward_edges, layout.backward_edges,
               layout.first_distance_bytes, layout.same_first_distance_edges,
               layout.mean_distance_bytes);
    }

    for (;;) {
        uint64_t start;
        uint64_t checksum;
        if (repetitions > MAX_REPETITIONS / 2) {
            break;
        }
        start = monotonic_ns();
        checksum = repeat_traversals(&w, repetitions);
        elapsed = monotonic_ns() - start;
        if (checksum != expected_per_pass * repetitions) {
            fprintf(stderr, "calibration checksum mismatch\n");
            workload_free(&w);
            return 1;
        }
        if (elapsed >= CALIBRATION_FLOOR_NS) {
            break;
        }
        repetitions *= 2;
    }

    if (elapsed > 0 && elapsed < TARGET_NS) {
        long double scaled = (long double)repetitions * (long double)TARGET_NS /
                             (long double)elapsed;
        if (scaled >= 1.0L && scaled <= (long double)MAX_REPETITIONS) {
            repetitions = (uint64_t)scaled;
        }
    }
    if (repetitions == 0) {
        repetitions = 1;
    }

    {
        uint64_t start = monotonic_ns();
        uint64_t checksum = repeat_traversals(&w, repetitions);
        uint64_t warmup_elapsed = monotonic_ns() - start;
        if (checksum != expected_per_pass * repetitions) {
            fprintf(stderr, "warmup checksum mismatch\n");
            workload_free(&w);
            return 1;
        }
        printf("CALIBRATION mode=%s n=%zu repetitions=%" PRIu64
               " warmup_elapsed_ns=%" PRIu64 "\n",
               mode_name(mode), n, repetitions, warmup_elapsed);
    }

    samples = malloc((size_t)rounds * sizeof(*samples));
    csv = fopen(output, "w");
    if (samples == NULL || csv == NULL) {
        fprintf(stderr, "failed to allocate samples or open %s\n", output);
        free(samples);
        if (csv != NULL) {
            fclose(csv);
        }
        workload_free(&w);
        return 1;
    }
    fprintf(csv, "mode,n,round,repetitions,elapsed_ns,work_per_pass,"
                 "ns_per_element,checksum,expected_checksum,requested_bytes,"
                 "usable_bytes,rss_kib\n");

    expected_total = expected_per_pass * repetitions;
    for (round_index = 0; round_index < rounds; ++round_index) {
        uint64_t start = monotonic_ns();
        uint64_t checksum = repeat_traversals(&w, repetitions);
        elapsed = monotonic_ns() - start;
        double ns_per_element = (double)elapsed / ((double)repetitions * (double)n);
        if (checksum != expected_total) {
            fprintf(stderr, "round %d checksum mismatch\n", round_index + 1);
            fclose(csv);
            free(samples);
            workload_free(&w);
            return 1;
        }
        samples[round_index] = ns_per_element;
        fprintf(csv, "%s,%zu,%d,%" PRIu64 ",%" PRIu64 ",%zu,%.6f,%" PRIu64
                ",%" PRIu64 ",%zu,%zu,%zu\n",
                mode_name(mode), n, round_index + 1, repetitions, elapsed, n,
                ns_per_element, checksum, expected_total, w.requested_bytes,
                w.usable_bytes, process_rss_kib());
        fflush(csv);
    }
    fclose(csv);

    qsort(samples, (size_t)rounds, sizeof(*samples), compare_double);
    printf("SUMMARY mode=%s n=%zu rounds=%d repetitions=%" PRIu64
           " min_ns_per_element=%.6f median_ns_per_element=%.6f "
           "max_ns_per_element=%.6f median_ms_per_pass=%.6f\n",
           mode_name(mode), n, rounds, repetitions, samples[0],
           samples[rounds / 2], samples[rounds - 1],
           samples[rounds / 2] * (double)n / 1000000.0);
    printf("CHECKSUM mode=%s n=%zu repetitions=%" PRIu64
           " value=%" PRIu64 " status=consistent\n",
           mode_name(mode), n, repetitions, expected_total);

    free(samples);
    workload_free(&w);
    return 0;
}
