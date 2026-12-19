#define _POSIX_C_SOURCE 200809L

#include "dynamic_array.h"

#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define TIMER_ITERATIONS 200000

static uint64_t now_ns(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        perror("clock_gettime");
        exit(1);
    }
    return (uint64_t)ts.tv_sec * UINT64_C(1000000000) + (uint64_t)ts.tv_nsec;
}

static uint64_t splitmix64(uint64_t x) {
    x += UINT64_C(0x9e3779b97f4a7c15);
    x = (x ^ (x >> 30)) * UINT64_C(0xbf58476d1ce4e5b9);
    x = (x ^ (x >> 27)) * UINT64_C(0x94d049bb133111eb);
    return x ^ (x >> 31);
}

static int compare_u64(const void *left, const void *right) {
    uint64_t a = *(const uint64_t *)left;
    uint64_t b = *(const uint64_t *)right;
    return (a > b) - (a < b);
}

static int compare_double(const void *left, const void *right) {
    double a = *(const double *)left;
    double b = *(const double *)right;
    return (a > b) - (a < b);
}

static uint64_t median_u64(uint64_t *values, size_t count) {
    qsort(values, count, sizeof(*values), compare_u64);
    if (count % 2 == 1) return values[count / 2];
    return values[count / 2 - 1] / 2 + values[count / 2] / 2;
}

static double median_double(double *values, size_t count) {
    qsort(values, count, sizeof(*values), compare_double);
    if (count % 2 == 1) return values[count / 2];
    return (values[count / 2 - 1] + values[count / 2]) / 2.0;
}

static uint64_t expected_checksum(const uint64_t *values, size_t n) {
    uint64_t checksum = 0;
    size_t i;
    for (i = 0; i < n; ++i) checksum ^= values[i];
    return checksum;
}

static uint64_t array_checksum(const uint64_array *a) {
    uint64_t checksum = 0;
    size_t i;
    for (i = 0; i < a->len; ++i) checksum ^= a->data[i];
    return checksum;
}

static FILE *open_csv(const char *path, const char *header) {
    FILE *file;
    if (path == NULL) return NULL;
    file = fopen(path, "w");
    if (file == NULL) {
        fprintf(stderr, "fopen failed errno=%d\n", errno);
        exit(1);
    }
    fputs(header, file);
    return file;
}

static void close_csv(FILE *file) {
    if (file != NULL && fclose(file) != 0) {
        fprintf(stderr, "fclose failed\n");
        exit(1);
    }
}

static void run_timer(int rounds, const char *timer_path) {
    FILE *timer = open_csv(timer_path,
                           "round,iterations,sum_interval_ns,ns_per_empty_interval\n");
    int round;

    for (round = 1; round <= rounds; ++round) {
        uint64_t sum = 0;
        int i;
        for (i = 0; i < TIMER_ITERATIONS; ++i) {
            uint64_t before = now_ns();
            uint64_t after = now_ns();
            sum += after - before;
        }
        if (timer != NULL) {
            fprintf(timer, "%d,%d,%" PRIu64 ",%.6f\n", round, TIMER_ITERATIONS,
                    sum, (double)sum / TIMER_ITERATIONS);
        }
        printf("TIMER round=%d ns_per_empty_interval=%.3f\n", round,
               (double)sum / TIMER_ITERATIONS);
    }
    close_csv(timer);
}

typedef struct {
    size_t n;
    int rounds;
    int timer_only;
    const char *rounds_path;
    const char *timeline_path;
    const char *expansions_path;
    const char *timer_path;
} config;

static size_t parse_size(const char *text, const char *name) {
    char *end = NULL;
    unsigned long long value;
    errno = 0;
    value = strtoull(text, &end, 10);
    if (errno != 0 || end == text || *end != '\0' || value == 0) {
        fprintf(stderr, "invalid %s\n", name);
        exit(2);
    }
    return (size_t)value;
}

static config parse_config(int argc, char **argv) {
    config cfg;
    int i;
    memset(&cfg, 0, sizeof(cfg));
    cfg.rounds = 5;

    for (i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "--n") == 0 && i + 1 < argc) {
            cfg.n = parse_size(argv[++i], "--n");
        } else if (strcmp(argv[i], "--rounds") == 0 && i + 1 < argc) {
            cfg.rounds = (int)parse_size(argv[++i], "--rounds");
        } else if (strcmp(argv[i], "--rounds-csv") == 0 && i + 1 < argc) {
            cfg.rounds_path = argv[++i];
        } else if (strcmp(argv[i], "--timeline-csv") == 0 && i + 1 < argc) {
            cfg.timeline_path = argv[++i];
        } else if (strcmp(argv[i], "--expansions-csv") == 0 && i + 1 < argc) {
            cfg.expansions_path = argv[++i];
        } else if (strcmp(argv[i], "--timer-csv") == 0 && i + 1 < argc) {
            cfg.timer_path = argv[++i];
        } else if (strcmp(argv[i], "--timer-only") == 0) {
            cfg.timer_only = 1;
        } else {
            fprintf(stderr, "usage: %s [--n N] [--rounds R] [--rounds-csv PATH] "
                    "[--timeline-csv PATH] [--expansions-csv PATH] "
                    "[--timer-only --timer-csv PATH]\n", argv[0]);
            exit(2);
        }
    }
    if (!cfg.timer_only && cfg.n == 0) {
        fprintf(stderr, "--n is required unless --timer-only is used\n");
        exit(2);
    }
    return cfg;
}

int main(int argc, char **argv) {
    config cfg = parse_config(argc, argv);
    uint64_t *values = NULL;
    uint64_t expected;
    uint64_t *samples = NULL;
    uint64_t *round_totals = NULL;
    size_t *moved = NULL;
    size_t *capacity_after = NULL;
    uint64_t *cumulative = NULL;
    FILE *rounds_file = NULL;
    FILE *expansions = NULL;
    int round;
    size_t i;
    struct timespec resolution;

    if (clock_getres(CLOCK_MONOTONIC, &resolution) != 0) {
        perror("clock_getres");
        return 1;
    }
    printf("CLOCK_RESOLUTION_NS %" PRIu64 "\n",
           (uint64_t)resolution.tv_sec * UINT64_C(1000000000) +
           (uint64_t)resolution.tv_nsec);

    if (cfg.timer_only) {
        run_timer(cfg.rounds, cfg.timer_path);
        return 0;
    }

    values = malloc(cfg.n * sizeof(*values));
    if (values == NULL) return 1;
    for (i = 0; i < cfg.n; ++i) values[i] = splitmix64(UINT64_C(20261219) + i);
    expected = expected_checksum(values, cfg.n);

    round_totals = calloc((size_t)cfg.rounds, sizeof(*round_totals));
    if (round_totals == NULL) return 1;
    if (cfg.timeline_path != NULL) {
        samples = calloc((size_t)cfg.rounds * cfg.n, sizeof(*samples));
        moved = calloc(cfg.n, sizeof(*moved));
        capacity_after = calloc(cfg.n, sizeof(*capacity_after));
        cumulative = calloc((size_t)cfg.rounds, sizeof(*cumulative));
        if (samples == NULL || moved == NULL || capacity_after == NULL ||
            cumulative == NULL) {
            return 1;
        }
    }

    rounds_file = open_csv(cfg.rounds_path,
                           "mode,n,round,total_ns,checksum,expected_checksum,"
                           "expansions,total_moved,final_capacity,max_moved\n");
    if (cfg.expansions_path != NULL) {
        expansions = open_csv(cfg.expansions_path,
                              "round,op_index,moved,old_capacity,new_capacity,elapsed_ns\n");
    }

    for (round = 1; round <= cfg.rounds; ++round) {
        uint64_array a;
        uint64_t total_ns;
        uint64_t checksum;
        size_t max_moved = 0;

        if (!array_init(&a, 8)) return 1;
        if (samples == NULL) {
            uint64_t before = now_ns();
            for (i = 0; i < cfg.n; ++i) {
                if (!array_push(&a, values[i], NULL)) return 1;
            }
            total_ns = now_ns() - before;
        } else {
            uint64_t sum_intervals = 0;
            for (i = 0; i < cfg.n; ++i) {
                uint64_t before;
                uint64_t after;
                push_event event;
                before = now_ns();
                if (!array_push(&a, values[i], &event)) return 1;
                after = now_ns();
                samples[(size_t)(round - 1) * cfg.n + i] = after - before;
                sum_intervals += after - before;

                if (round == 1) {
                    moved[i] = event.moved;
                    capacity_after[i] = event.new_capacity;
                } else if (moved[i] != event.moved ||
                           capacity_after[i] != event.new_capacity) {
                    fprintf(stderr, "nondeterministic expansion metadata\n");
                    return 1;
                }
                if (event.moved > max_moved) max_moved = event.moved;
                if (event.expanded && expansions != NULL) {
                    fprintf(expansions, "%d,%zu,%zu,%zu,%zu,%" PRIu64 "\n",
                            round, i + 1, event.moved, event.old_capacity,
                            event.new_capacity, after - before);
                }
            }
            total_ns = sum_intervals;
        }

        checksum = array_checksum(&a);
        if (checksum != expected) {
            fprintf(stderr, "checksum mismatch round=%d\n", round);
            return 1;
        }
        for (i = 0; i < a.len; ++i) {
            if (a.data[i] != values[i]) {
                fprintf(stderr, "value mismatch index=%zu round=%d\n", i, round);
                return 1;
            }
        }

        if (a.expansions > 0) max_moved = a.cap / 2;
        round_totals[round - 1] = total_ns;
        if (rounds_file != NULL) {
            fprintf(rounds_file, "%s,%zu,%d,%" PRIu64 ",%016" PRIx64 ",%016" PRIx64
                    ",%zu,%zu,%zu,%zu\n",
                    samples == NULL ? "batch" : "timeline", cfg.n, round, total_ns,
                    checksum, expected, a.expansions, a.total_moved, a.cap, max_moved);
        }
        printf("ROUND mode=%s n=%zu round=%d total_ns=%" PRIu64 "\n",
               samples == NULL ? "batch" : "timeline", cfg.n, round, total_ns);
        array_free(&a);
    }

    {
        uint64_t *sorted_totals = malloc((size_t)cfg.rounds * sizeof(*sorted_totals));
        uint64_t median_total;
        if (sorted_totals == NULL) return 1;
        memcpy(sorted_totals, round_totals, (size_t)cfg.rounds * sizeof(*sorted_totals));
        median_total = median_u64(sorted_totals, (size_t)cfg.rounds);
        printf("RESULT mode=%s n=%zu rounds=%d median_total_ns=%" PRIu64
               " median_ns_push=%.3f\n",
               samples == NULL ? "batch" : "timeline", cfg.n, cfg.rounds,
               median_total, (double)median_total / cfg.n);
        free(sorted_totals);
    }

    if (samples != NULL && cfg.timeline_path != NULL) {
        FILE *timeline = open_csv(cfg.timeline_path,
                                  "op_index,rounds,is_expansion,moved_elements,"
                                  "capacity_after,median_op_ns,min_op_ns,max_op_ns,"
                                  "median_cumulative_ns_per_push,cumulative_moved,"
                                  "cumulative_moved_per_push\n");
        uint64_t *op_samples = malloc((size_t)cfg.rounds * sizeof(*op_samples));
        double *cum_samples = malloc((size_t)cfg.rounds * sizeof(*cum_samples));
        double *ordinary_medians = malloc(cfg.n * sizeof(*ordinary_medians));
        size_t ordinary_count = 0;
        size_t cumulative_moved = 0;
        uint64_t max_expansion_median = 0;
        size_t max_expansion_op = 0;
        size_t max_expansion_moved = 0;

        if (op_samples == NULL || cum_samples == NULL || ordinary_medians == NULL) {
            return 1;
        }

        for (i = 0; i < cfg.n; ++i) {
            uint64_t op_median;
            uint64_t op_min;
            uint64_t op_max;
            double cumulative_median;

            for (round = 1; round <= cfg.rounds; ++round) {
                op_samples[round - 1] = samples[(size_t)(round - 1) * cfg.n + i];
            }
            op_median = median_u64(op_samples, (size_t)cfg.rounds);
            op_min = op_samples[0];
            op_max = op_samples[cfg.rounds - 1];

            for (round = 1; round <= cfg.rounds; ++round) {
                cumulative[round - 1] += samples[(size_t)(round - 1) * cfg.n + i];
                cum_samples[round - 1] =
                    (double)cumulative[round - 1] / (double)(i + 1);
            }
            cumulative_median = median_double(cum_samples, (size_t)cfg.rounds);
            cumulative_moved += moved[i];

            if (moved[i] > 0) {
                if (op_median > max_expansion_median) {
                    max_expansion_median = op_median;
                    max_expansion_op = i + 1;
                    max_expansion_moved = moved[i];
                }
            } else {
                ordinary_medians[ordinary_count++] = (double)op_median;
            }

            fprintf(timeline, "%zu,%d,%d,%zu,%zu,%" PRIu64 ",%" PRIu64 ",%" PRIu64
                    ",%.6f,%zu,%.9f\n",
                    i + 1, cfg.rounds, moved[i] > 0, moved[i], capacity_after[i],
                    op_median, op_min, op_max, cumulative_median, cumulative_moved,
                    (double)cumulative_moved / (i + 1));
        }

        {
            double baseline = median_double(ordinary_medians, ordinary_count);
            printf("TIMELINE_BASELINE n=%zu ordinary_op_median_ns=%.3f\n", cfg.n, baseline);
            printf("TIMELINE_MAX_EXPANSION op=%zu moved=%zu median_op_ns=%" PRIu64
                   " ratio_to_baseline=%.2f\n",
                   max_expansion_op, max_expansion_moved, max_expansion_median,
                   (double)max_expansion_median / baseline);
            printf("CUMULATIVE_FINAL op=%zu moved=%zu moved_per_push=%.9f\n",
                   cfg.n, cumulative_moved, (double)cumulative_moved / cfg.n);
        }

        free(op_samples);
        free(cum_samples);
        free(ordinary_medians);
        close_csv(timeline);
    }

    close_csv(rounds_file);
    close_csv(expansions);
    free(values);
    free(round_totals);
    free(samples);
    free(moved);
    free(capacity_after);
    free(cumulative);
    return 0;
}
