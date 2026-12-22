#include "growth_array.h"

#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

typedef struct phase_stats {
    size_t stop_start;
    size_t stop_end;
    uint64_t stop_count;
    uint64_t unused_sum;
    long double unused_fraction_sum;
    size_t max_unused;
    size_t max_unused_at_n;
    long double moved_ratio_min;
    size_t moved_ratio_min_at_n;
    long double moved_ratio_max;
    size_t moved_ratio_max_at_n;
} phase_stats;

typedef struct round_result {
    size_t growth_count;
    uint64_t moved_elements;
    size_t peak_capacity;
    size_t final_capacity;
    size_t final_unused;
    size_t peak_transient;
    phase_stats phase;
} round_result;

static int expect_int(const char *what, int actual, int expected) {
    if (actual != expected) {
        fprintf(stderr,
                "SELF_TEST_FAIL %s actual=%d expected=%d\n",
                what, actual, expected);
        return -1;
    }
    return 0;
}

static int expect_size(const char *what, size_t actual, size_t expected) {
    if (actual != expected) {
        fprintf(stderr,
                "SELF_TEST_FAIL %s actual=%zu expected=%zu\n",
                what, actual, expected);
        return -1;
    }
    return 0;
}

static int test_rounding_sequence(growth_factor factor,
                                  const size_t *expected, size_t length) {
    size_t current = expected[0];
    size_t i;

    for (i = 1; i < length; i++) {
        size_t next = 0;
        growth_status status =
            growth_next_capacity(current, factor, &next);
        if (status != GROWTH_OK ||
            expect_size("rounding", next, expected[i]) != 0) {
            fprintf(stderr,
                    "SELF_TEST_FAIL factor=%s step=%zu status=%d\n",
                    growth_factor_label(factor), i, (int)status);
            return -1;
        }
        current = next;
    }

    printf("SELF_TEST rounding factor=%s rational=%s steps=%zu PASS\n",
           growth_factor_label(factor), growth_factor_rational(factor),
           length - 1);
    return 0;
}

static int run_self_tests(void) {
    static const size_t seq_1_5[] = {
        8, 12, 18, 27, 41, 62, 93, 140, 210, 315
    };
    static const size_t seq_2[] = {
        8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096
    };
    static const size_t seq_phi[] = {
        8, 13, 22, 36, 59, 96, 156, 253, 410, 664
    };
    static const growth_factor factors[] = {
        GROWTH_1_5, GROWTH_2, GROWTH_PHI
    };
    size_t f;

    if (test_rounding_sequence(GROWTH_1_5, seq_1_5,
                               sizeof(seq_1_5) / sizeof(seq_1_5[0])) != 0 ||
        test_rounding_sequence(GROWTH_2, seq_2,
                               sizeof(seq_2) / sizeof(seq_2[0])) != 0 ||
        test_rounding_sequence(GROWTH_PHI, seq_phi,
                               sizeof(seq_phi) / sizeof(seq_phi[0])) != 0) {
        return -1;
    }

    for (f = 0; f < sizeof(factors) / sizeof(factors[0]); f++) {
        growth_array a;
        size_t i;
        growth_status status =
            growth_array_init(&a, factors[f], 8);
        if (status != GROWTH_OK) {
            fprintf(stderr, "SELF_TEST_FAIL init factor=%s status=%d\n",
                    growth_factor_label(factors[f]), (int)status);
            return -1;
        }

        for (i = 0; i < 1000; i++) {
            status = growth_array_push(&a, (uint64_t)i);
            if (status != GROWTH_OK) {
                fprintf(stderr, "SELF_TEST_FAIL push factor=%s i=%zu status=%d\n",
                        growth_factor_label(factors[f]), i, (int)status);
                growth_array_free(&a);
                return -1;
            }
        }
        for (i = 0; i < 1000; i++) {
            uint64_t value = UINT64_MAX;
            status = growth_array_get(&a, i, &value);
            if (status != GROWTH_OK || value != (uint64_t)i) {
                fprintf(stderr,
                        "SELF_TEST_FAIL value factor=%s i=%zu status=%d value=%" PRIu64 "\n",
                        growth_factor_label(factors[f]), i,
                        (int)status, value);
                growth_array_free(&a);
                return -1;
            }
        }
        if (a.growth_count == 0 || a.moved_elements == 0) {
            fprintf(stderr, "SELF_TEST_FAIL counters factor=%s\n",
                    growth_factor_label(factors[f]));
            growth_array_free(&a);
            return -1;
        }
        printf("SELF_TEST push1000 factor=%s growth=%zu moved=%" PRIu64
               " capacity=%zu PASS\n",
               growth_factor_label(factors[f]), a.growth_count,
               a.moved_elements, a.capacity);
        growth_array_free(&a);
    }

    for (f = 0; f < sizeof(factors) / sizeof(factors[0]); f++) {
        size_t out = 0;
        growth_array a;
        growth_status status = growth_next_capacity(
            GROWTH_MAX_CAPACITY, factors[f], &out);
        if (expect_int("next_overflow", (int)status,
                       (int)GROWTH_ERR_OVERFLOW) != 0) {
            return -1;
        }
        status = growth_array_init(&a, factors[f],
                                   GROWTH_MAX_CAPACITY + 1);
        if (expect_int("init_overflow", (int)status,
                       (int)GROWTH_ERR_ARGUMENT) != 0) {
            return -1;
        }
    }
    printf("SELF_TEST overflow all factors PASS\n");
    printf("SELF_TEST=PASS\n");
    return 0;
}

static void update_phase_stats(growth_array *a, size_t phase_start,
                               phase_stats *phase) {
    size_t n = a->size;
    size_t unused;
    long double ratio;

    if (n < phase_start) {
        return;
    }

    unused = a->capacity - n;
    phase->stop_count++;
    phase->unused_sum += (uint64_t)unused;
    phase->unused_fraction_sum +=
        (long double)unused / (long double)a->capacity;

    if (phase->stop_count == 1 || unused > phase->max_unused) {
        phase->max_unused = unused;
        phase->max_unused_at_n = n;
    }

    ratio = (long double)a->moved_elements / (long double)n;
    if (phase->stop_count == 1 || ratio < phase->moved_ratio_min) {
        phase->moved_ratio_min = ratio;
        phase->moved_ratio_min_at_n = n;
    }
    if (phase->stop_count == 1 || ratio > phase->moved_ratio_max) {
        phase->moved_ratio_max = ratio;
        phase->moved_ratio_max_at_n = n;
    }
}

static int run_one_round(growth_factor factor, int round_index, size_t n,
                         size_t initial_capacity, size_t phase_start,
                         FILE *events_csv, FILE *rounds_csv,
                         FILE *phase_csv, round_result *result) {
    growth_array a;
    growth_status status;
    phase_stats phase;
    size_t i;

    memset(&phase, 0, sizeof(phase));
    phase.stop_start = phase_start;
    phase.stop_end = n;

    status = growth_array_init(&a, factor, initial_capacity);
    if (status != GROWTH_OK) {
        fprintf(stderr, "INIT_FAIL factor=%s status=%d\n",
                growth_factor_label(factor), (int)status);
        return -1;
    }

    for (i = 0; i < n; i++) {
        int will_grow = (a.size == a.capacity);
        size_t old_capacity = a.capacity;
        size_t push_index = a.size + 1;
        uint64_t moved_before = a.moved_elements;

        status = growth_array_push(&a, (uint64_t)i);
        if (status != GROWTH_OK) {
            fprintf(stderr,
                    "PUSH_FAIL factor=%s round=%d i=%zu status=%d\n",
                    growth_factor_label(factor), round_index, i,
                    (int)status);
            growth_array_free(&a);
            return -1;
        }

        if (will_grow) {
            size_t transient = old_capacity + a.capacity;
            fprintf(events_csv,
                    "%s,%d,%zu,%zu,%zu,%zu,%" PRIu64 ",%" PRIu64 ",%zu\n",
                    growth_factor_label(factor), round_index,
                    a.growth_count, push_index, old_capacity, a.capacity,
                    a.moved_elements - moved_before, a.moved_elements,
                    transient);
        }

        update_phase_stats(&a, phase_start, &phase);
    }

    for (i = 0; i < n; i++) {
        uint64_t value = 0;
        status = growth_array_get(&a, i, &value);
        if (status != GROWTH_OK || value != (uint64_t)i) {
            fprintf(stderr,
                    "VERIFY_FAIL factor=%s round=%d i=%zu status=%d value=%" PRIu64 "\n",
                    growth_factor_label(factor), round_index, i,
                    (int)status, value);
            growth_array_free(&a);
            return -1;
        }
    }

    if (a.size != n || a.capacity < n || phase.stop_count == 0) {
        fprintf(stderr, "STATE_FAIL factor=%s round=%d\n",
                growth_factor_label(factor), round_index);
        growth_array_free(&a);
        return -1;
    }

    result->growth_count = a.growth_count;
    result->moved_elements = a.moved_elements;
    result->peak_capacity = a.peak_capacity;
    result->final_capacity = a.capacity;
    result->final_unused = a.capacity - a.size;
    result->peak_transient = a.peak_transient_slots;
    result->phase = phase;

    fprintf(rounds_csv,
            "%s,%d,%zu,%zu,%zu,%zu,%" PRIu64 ",%zu,%zu,%zu,%.9f,%zu,PASS\n",
            growth_factor_label(factor), round_index, n, initial_capacity,
            a.growth_count, a.growth_count + 1, a.moved_elements,
            a.peak_capacity, a.capacity, result->final_unused,
            (double)result->final_unused / (double)a.capacity,
            result->peak_transient);

    fprintf(phase_csv,
            "%s,%d,%zu,%zu,%" PRIu64 ",%.6f,%.9Lf,%zu,%zu,%.9Lf,%zu,%.9Lf,%zu\n",
            growth_factor_label(factor), round_index, phase.stop_start,
            phase.stop_end, phase.stop_count,
            (double)phase.unused_sum / (double)phase.stop_count,
            phase.unused_fraction_sum / (long double)phase.stop_count,
            phase.max_unused, phase.max_unused_at_n,
            phase.moved_ratio_min, phase.moved_ratio_min_at_n,
            phase.moved_ratio_max, phase.moved_ratio_max_at_n);

    printf("ROUND factor=%s round=%d n=%zu growth=%zu moved=%" PRIu64
           " peak=%zu final=%zu unused=%zu unused_fraction=%.6f"
           " transient=%zu verify=PASS\n",
           growth_factor_label(factor), round_index, n, a.growth_count,
           a.moved_elements, a.peak_capacity, a.capacity,
           result->final_unused,
           (double)result->final_unused / (double)a.capacity,
           result->peak_transient);

    printf("PHASE factor=%s round=%d stops=%" PRIu64
           " mean_unused=%.3f mean_fraction=%.6Lf max_unused=%zu"
           " max_at=%zu moved_per_push_min=%.6Lf@%zu"
           " moved_per_push_max=%.6Lf@%zu\n",
           growth_factor_label(factor), round_index, phase.stop_count,
           (double)phase.unused_sum / (double)phase.stop_count,
           phase.unused_fraction_sum / (long double)phase.stop_count,
           phase.max_unused, phase.max_unused_at_n,
           phase.moved_ratio_min, phase.moved_ratio_min_at_n,
           phase.moved_ratio_max, phase.moved_ratio_max_at_n);

    growth_array_free(&a);
    return 0;
}

static size_t min_size(size_t a, size_t b) { return a < b ? a : b; }
static size_t max_size(size_t a, size_t b) { return a > b ? a : b; }
static uint64_t min_u64(uint64_t a, uint64_t b) { return a < b ? a : b; }
static uint64_t max_u64(uint64_t a, uint64_t b) { return a > b ? a : b; }

static void write_summary_csv(FILE *csv, growth_factor factor, int rounds,
                              size_t n, const round_result *results) {
    size_t growth_min = results[0].growth_count;
    size_t growth_max = results[0].growth_count;
    size_t cap_min = results[0].final_capacity;
    size_t cap_max = results[0].final_capacity;
    size_t unused_min = results[0].final_unused;
    size_t unused_max = results[0].final_unused;
    size_t transient_min = results[0].peak_transient;
    size_t transient_max = results[0].peak_transient;
    uint64_t moved_min = results[0].moved_elements;
    uint64_t moved_max = results[0].moved_elements;
    long double growth_sum = 0;
    long double moved_sum = 0;
    long double cap_sum = 0;
    long double unused_sum = 0;
    int r;

    for (r = 0; r < rounds; r++) {
        const round_result *x = &results[r];
        growth_min = min_size(growth_min, x->growth_count);
        growth_max = max_size(growth_max, x->growth_count);
        cap_min = min_size(cap_min, x->final_capacity);
        cap_max = max_size(cap_max, x->final_capacity);
        unused_min = min_size(unused_min, x->final_unused);
        unused_max = max_size(unused_max, x->final_unused);
        transient_min = min_size(transient_min, x->peak_transient);
        transient_max = max_size(transient_max, x->peak_transient);
        moved_min = min_u64(moved_min, x->moved_elements);
        moved_max = max_u64(moved_max, x->moved_elements);
        growth_sum += (long double)x->growth_count;
        moved_sum += (long double)x->moved_elements;
        cap_sum += (long double)x->final_capacity;
        unused_sum += (long double)x->final_unused;
    }

    fprintf(csv,
            "%s,%d,%zu,%zu,%zu,%.6Lf,%" PRIu64 ",%" PRIu64
            ",%.6Lf,%zu,%zu,%.6Lf,%zu,%zu,%.6Lf,%zu,%zu\n",
            growth_factor_label(factor), rounds, n, growth_min, growth_max,
            growth_sum / rounds, moved_min, moved_max,
            moved_sum / rounds, cap_min, cap_max, cap_sum / rounds,
            unused_min, unused_max, unused_sum / rounds,
            transient_min, transient_max);

    printf("SUMMARY factor=%s rounds=%d growth_mean=%.1Lf growth_range=%zu-%zu"
           " moved_mean=%.0Lf moved_range=%" PRIu64 "-%" PRIu64
           " final_capacity_mean=%.0Lf unused_mean=%.0Lf"
           " unused_range=%zu-%zu transient_range=%zu-%zu\n",
           growth_factor_label(factor), rounds, growth_sum / rounds,
           growth_min, growth_max, moved_sum / rounds, moved_min, moved_max,
           cap_sum / rounds, unused_sum / rounds, unused_min, unused_max,
           transient_min, transient_max);
}

static int parse_size(const char *text, size_t *out) {
    char *end = NULL;
    unsigned long long value;
    errno = 0;
    value = strtoull(text, &end, 10);
    if (errno != 0 || end == text || *end != '\0') {
        return -1;
    }
    *out = (size_t)value;
    return 0;
}

static void usage(const char *program) {
    fprintf(stderr,
            "Usage: %s [--n N] [--rounds R] [--initial C]"
            " [--phase-start N] [--results-dir DIR] [--self-test]\n",
            program);
}

int main(int argc, char **argv) {
    size_t n = 1000000;
    size_t initial_capacity = 8;
    size_t phase_start = 100000;
    int rounds = 5;
    const char *results_dir = "results";
    int self_test_only = 0;
    int argi;
    growth_factor factors[] = {GROWTH_1_5, GROWTH_2, GROWTH_PHI};
    round_result *all_results;
    FILE *events_csv = NULL;
    FILE *rounds_csv = NULL;
    FILE *phase_csv = NULL;
    FILE *summary_csv = NULL;
    char path[4096];
    int exit_code = 1;
    int f;
    int r;

    for (argi = 1; argi < argc; argi++) {
        if (strcmp(argv[argi], "--self-test") == 0) {
            self_test_only = 1;
        } else if (argi + 1 >= argc) {
            usage(argv[0]);
            return 2;
        } else if (strcmp(argv[argi], "--n") == 0) {
            if (parse_size(argv[++argi], &n) != 0) {
                usage(argv[0]);
                return 2;
            }
        } else if (strcmp(argv[argi], "--initial") == 0) {
            if (parse_size(argv[++argi], &initial_capacity) != 0) {
                usage(argv[0]);
                return 2;
            }
        } else if (strcmp(argv[argi], "--phase-start") == 0) {
            if (parse_size(argv[++argi], &phase_start) != 0) {
                usage(argv[0]);
                return 2;
            }
        } else if (strcmp(argv[argi], "--rounds") == 0) {
            size_t parsed;
            if (parse_size(argv[++argi], &parsed) != 0 || parsed == 0 ||
                parsed > 1000) {
                usage(argv[0]);
                return 2;
            }
            rounds = (int)parsed;
        } else if (strcmp(argv[argi], "--results-dir") == 0) {
            results_dir = argv[++argi];
        } else {
            usage(argv[0]);
            return 2;
        }
    }

    if (run_self_tests() != 0) {
        return 1;
    }
    if (self_test_only) {
        return 0;
    }
    if (n == 0 || initial_capacity == 0 || initial_capacity >= n ||
        phase_start == 0 || phase_start > n) {
        fprintf(stderr, "invalid size parameters\n");
        return 2;
    }

    if (mkdir(results_dir, 0755) != 0 && errno != EEXIST) {
        fprintf(stderr, "MKDIR_FAIL %s: %s\n", results_dir, strerror(errno));
        return 1;
    }

    all_results = calloc((size_t)rounds * 3, sizeof(*all_results));
    if (all_results == NULL) {
        fprintf(stderr, "calloc results failed\n");
        return 1;
    }

    snprintf(path, sizeof(path), "%s/growth-events.csv", results_dir);
    events_csv = fopen(path, "w");
    snprintf(path, sizeof(path), "%s/rounds.csv", results_dir);
    rounds_csv = fopen(path, "w");
    snprintf(path, sizeof(path), "%s/phase-summary.csv", results_dir);
    phase_csv = fopen(path, "w");
    snprintf(path, sizeof(path), "%s/summary.csv", results_dir);
    summary_csv = fopen(path, "w");

    if (events_csv == NULL || rounds_csv == NULL || phase_csv == NULL ||
        summary_csv == NULL) {
        fprintf(stderr, "fopen results failed: %s\n", strerror(errno));
        goto cleanup;
    }

    fprintf(events_csv,
            "factor,round,event_index,push_index,old_capacity,new_capacity,"
            "moved_elements,cumulative_moved,transient_slots\n");
    fprintf(rounds_csv,
            "factor,round,n,initial_capacity,growth_count,"
            "allocation_events_total,moved_elements,peak_capacity_slots,"
            "final_capacity_slots,final_unused_slots,final_unused_fraction,"
            "peak_transient_slots,verification\n");
    fprintf(phase_csv,
            "factor,round,stop_start,stop_end,stop_count,"
            "unused_slots_mean,unused_fraction_mean,unused_slots_max,"
            "unused_max_at_n,moved_per_push_min,moved_min_at_n,"
            "moved_per_push_max,moved_max_at_n\n");
    fprintf(summary_csv,
            "factor,rounds,n,growth_count_min,growth_count_max,"
            "growth_count_mean,moved_elements_min,moved_elements_max,"
            "moved_elements_mean,final_capacity_min,final_capacity_max,"
            "final_capacity_mean,final_unused_slots_min,"
            "final_unused_slots_max,final_unused_slots_mean,"
            "peak_transient_slots_min,peak_transient_slots_max\n");

    printf("PARAMETERS n=%zu rounds=%d initial_capacity=%zu"
           " phase_start=%zu element_bytes=%zu\n",
           n, rounds, initial_capacity, phase_start, sizeof(uint64_t));
    printf("RULE growth=new_capacity=ceil(old_capacity*p/q);"
           " initial allocation excluded from growth_count;"
           " explicit malloc+memcpy+free\n");

    for (f = 0; f < 3; f++) {
        for (r = 0; r < rounds; r++) {
            round_result *result =
                &all_results[(size_t)f * (size_t)rounds + (size_t)r];
            if (run_one_round(factors[f], r + 1, n, initial_capacity,
                              phase_start, events_csv, rounds_csv,
                              phase_csv, result) != 0) {
                goto cleanup;
            }
        }
        write_summary_csv(summary_csv, factors[f], rounds, n,
                          &all_results[(size_t)f * (size_t)rounds]);
    }

    printf("RUN_RESULT=PASS\n");
    exit_code = 0;

cleanup:
    if (events_csv != NULL) fclose(events_csv);
    if (rounds_csv != NULL) fclose(rounds_csv);
    if (phase_csv != NULL) fclose(phase_csv);
    if (summary_csv != NULL) fclose(summary_csv);
    free(all_results);
    return exit_code;
}
