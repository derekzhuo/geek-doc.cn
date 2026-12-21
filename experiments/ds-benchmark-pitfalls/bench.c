#define _GNU_SOURCE
#include <errno.h>
#include <inttypes.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <time.h>
#include <unistd.h>

#define OPT_N UINT64_C(1000000)
#define OPT_ROUNDS 9
#define WARM_N UINT64_C(8000000)
#define WARM_ROUNDS 15
#define CLOCK_TRIALS 20000
#define CLOCK_ROUNDS 9
#define NOISE_N UINT64_C(4000000)
#define NOISE_BASELINE 12
#define NOISE_NEIGHBOR 10
#define NOISE_RECOVERY 8

static uint64_t g_sink;
static volatile uint64_t g_volatile_sink;
static uint64_t g_burner_sink;

static uint64_t *make_array(size_t n);

static void die(const char *what)
{
    fprintf(stderr, "ERROR: %s: %s\n", what, strerror(errno));
    exit(1);
}

static uint64_t now_ns(clockid_t clock_id)
{
    struct timespec ts;
    if (clock_gettime(clock_id, &ts) != 0) {
        die("clock_gettime");
    }
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static uint64_t resolution_ns(clockid_t clock_id)
{
    struct timespec ts;
    if (clock_getres(clock_id, &ts) != 0) {
        die("clock_getres");
    }
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static int cmp_u64(const void *a, const void *b)
{
    uint64_t x = *(const uint64_t *)a;
    uint64_t y = *(const uint64_t *)b;
    return x < y ? -1 : (x > y ? 1 : 0);
}

static uint64_t median_u64(uint64_t *values, size_t n)
{
    qsort(values, n, sizeof(values[0]), cmp_u64);
    if (n % 2 == 1) {
        return values[n / 2];
    }
    return (values[n / 2 - 1] + values[n / 2]) / 2;
}

static uint64_t percentile_u64(uint64_t *sorted, size_t n, double p)
{
    size_t idx = (size_t)((double)(n - 1) * p);
    return sorted[idx];
}

static FILE *open_csv(const char *dir, const char *name, const char *header)
{
    char path[4096];
    FILE *fp;
    snprintf(path, sizeof(path), "%s/%s", dir, name);
    fp = fopen(path, "w");
    if (fp == NULL) {
        die(path);
    }
    fprintf(fp, "%s\n", header);
    return fp;
}

/* ---------- 1. compiler elimination ---------- */

static uint64_t mix(uint64_t x)
{
    x = x * 6364136223846793005ULL + 1442695040888963407ULL;
    x ^= x >> 33;
    return x;
}

__attribute__((noinline)) static void sum_dead(const uint64_t *a, size_t n)
{
    uint64_t sum = 0;
    for (size_t i = 0; i < n; ++i) {
        sum += a[i] ^ (uint64_t)i;
    }
    (void)sum;
}

__attribute__((noinline)) static void sum_volatile(const uint64_t *a, size_t n)
{
    uint64_t sum = 0;
    for (size_t i = 0; i < n; ++i) {
        sum += a[i] ^ (uint64_t)i;
        g_volatile_sink = sum;
    }
}

__attribute__((noinline)) static uint64_t sum_blackbox(const uint64_t *a, size_t n)
{
    uint64_t sum = 0;
    for (size_t i = 0; i < n; ++i) {
        sum += a[i] ^ (uint64_t)i;
    }
    __asm__ volatile("" : "+r"(sum));
    return sum;
}

static void run_opt(const char *dir)
{
    const char *names[3] = {"dead", "volatile", "blackbox"};
    uint64_t elapsed[3][OPT_ROUNDS];
    uint64_t expected = 0;
    uint64_t *a = make_array((size_t)OPT_N);
    FILE *csv = open_csv(dir, "opt.csv",
                         "variant,round,iterations,elapsed_ns,ns_per_iter,checksum");

    for (size_t r = 0; r < OPT_ROUNDS; ++r) {
        for (int k = 0; k < 3; ++k) {
            int v = (k + (int)r) % 3; /* rotate variant order */
            uint64_t begin, end, checksum = 0;
            begin = now_ns(CLOCK_MONOTONIC);
            if (v == 0) {
                sum_dead(a, (size_t)OPT_N);
            } else if (v == 1) {
                sum_volatile(a, (size_t)OPT_N);
                checksum = g_volatile_sink;
            } else {
                checksum = sum_blackbox(a, (size_t)OPT_N);
                g_sink ^= checksum;
            }
            end = now_ns(CLOCK_MONOTONIC);
            if (v == 2) {
                if (r == 0) {
                    expected = checksum;
                } else if (checksum != expected) {
                    fprintf(stderr, "ERROR: opt checksum mismatch at %zu\n", r);
                    exit(1);
                }
            }
            elapsed[v][r] = end - begin;
            fprintf(csv, "%s,%zu,%" PRIu64 ",%" PRIu64 ",%.9f,%" PRIu64 "\n",
                    names[v], r, OPT_N, elapsed[v][r],
                    (double)elapsed[v][r] / (double)OPT_N, checksum);
        }
    }
    fclose(csv);

    for (int v = 0; v < 3; ++v) {
        uint64_t sorted[OPT_ROUNDS];
        memcpy(sorted, elapsed[v], sizeof(sorted));
        uint64_t med = median_u64(sorted, OPT_ROUNDS);
        uint64_t min = sorted[0];
        uint64_t max = sorted[OPT_ROUNDS - 1];
        printf("OPT %-8s median_ns_per_iter=%.6f min=%.6f max=%.6f "
               "median_total_ns=%" PRIu64 "\n",
               names[v], (double)med / (double)OPT_N,
               (double)min / (double)OPT_N,
               (double)max / (double)OPT_N, med);
    }
    printf("OPT blackbox_checksum=%" PRIu64 " (same in all rounds)\n", expected);
    free(a);
}

/* ---------- shared array workload ---------- */

__attribute__((noinline)) static uint64_t array_sum(const uint64_t *a, size_t n)
{
    uint64_t sum = 0;
    for (size_t i = 0; i < n; ++i) {
        sum += a[i] ^ (uint64_t)i;
    }
    __asm__ volatile("" : "+r"(sum));
    return sum;
}

static uint64_t *make_array(size_t n)
{
    uint64_t *a = malloc(n * sizeof(*a));
    if (a == NULL) {
        die("malloc array");
    }
    for (size_t i = 0; i < n; ++i) {
        a[i] = 0x9e3779b97f4a7c15ULL * (i + 1);
    }
    return a;
}

/* ---------- 2. missing warmup ---------- */

static void run_warmup(const char *dir)
{
    size_t bytes = (size_t)WARM_N * sizeof(uint64_t);
    long page_size = sysconf(_SC_PAGESIZE);
    uint64_t *a = mmap(NULL, bytes, PROT_READ | PROT_WRITE,
                       MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    uint64_t elapsed[WARM_ROUNDS];
    uint64_t minor_faults[WARM_ROUNDS];
    uint64_t first_checksum = 0;
    FILE *csv;

    if (a == MAP_FAILED) {
        die("mmap warmup array");
    }
    printf("WARM fresh_mmap_bytes=%zu page_size=%ld\n", bytes, page_size);

    csv = open_csv(dir, "warmup.csv",
                   "round,elements,elapsed_ns,ns_per_element,minor_faults,checksum");
    for (size_t r = 0; r < WARM_ROUNDS; ++r) {
        struct rusage ru_before, ru_after;
        uint64_t begin, end, checksum;
        getrusage(RUSAGE_SELF, &ru_before);
        begin = now_ns(CLOCK_MONOTONIC);
        checksum = array_sum(a, (size_t)WARM_N);
        end = now_ns(CLOCK_MONOTONIC);
        getrusage(RUSAGE_SELF, &ru_after);
        if (r == 0) {
            first_checksum = checksum;
        } else if (checksum != first_checksum) {
            fprintf(stderr, "ERROR: warmup checksum mismatch at %zu\n", r);
            exit(1);
        }
        elapsed[r] = end - begin;
        minor_faults[r] = (uint64_t)(ru_after.ru_minflt - ru_before.ru_minflt);
        fprintf(csv, "%zu,%" PRIu64 ",%" PRIu64 ",%.6f,%" PRIu64 ",%" PRIu64 "\n",
                r, WARM_N, elapsed[r],
                (double)elapsed[r] / (double)WARM_N,
                minor_faults[r], checksum);
    }
    fclose(csv);

    uint64_t all[WARM_ROUNDS];
    uint64_t steady_count = WARM_ROUNDS - 1;
    uint64_t steady[WARM_ROUNDS - 1];
    memcpy(all, elapsed, sizeof(all));
    memcpy(steady, elapsed + 1, sizeof(steady));
    uint64_t all_med = median_u64(all, WARM_ROUNDS);
    uint64_t steady_med = median_u64(steady, steady_count);
    qsort(steady, steady_count, sizeof(steady[0]), cmp_u64);
    uint64_t min = steady[0];
    uint64_t max = steady[steady_count - 1];
    g_sink ^= first_checksum;

    printf("WARM first_ns=%" PRIu64 " first_ns_per_element=%.6f "
           "first_minor_faults=%" PRIu64 "\n",
           elapsed[0], (double)elapsed[0] / (double)WARM_N, minor_faults[0]);
    printf("WARM steady_median_ns=%" PRIu64 " steady_ns_per_element=%.6f "
           "min_ns=%" PRIu64 " max_ns=%" PRIu64 "\n",
           steady_med, (double)steady_med / (double)WARM_N, min, max);
    printf("WARM all_rounds_median_ns=%" PRIu64
           " first_over_steady=%.3f steady_minor_faults=%" PRIu64 "\n",
           all_med, (double)elapsed[0] / (double)steady_med,
           minor_faults[WARM_ROUNDS - 1]);
    munmap(a, bytes);
}

/* ---------- 3. clock resolution and batching ---------- */

__attribute__((noinline)) static uint64_t short_work(uint64_t x)
{
    for (int i = 0; i < 64; ++i) {
        x = mix(x);
    }
    return x;
}

static void clock_one(clockid_t clock_id, const char *name, const char *dir)
{
    uint64_t *samples = malloc(CLOCK_TRIALS * sizeof(*samples));
    uint64_t zero = 0;
    uint64_t x = 0xabcdef0123456789ULL;
    char filename[128];
    FILE *csv;

    if (samples == NULL) {
        die("malloc clock samples");
    }
    snprintf(filename, sizeof(filename), "clock_single_%s.csv", name);
    csv = open_csv(dir, filename, "clock,trial,elapsed_ns");
    for (int i = 0; i < CLOCK_TRIALS; ++i) {
        uint64_t begin = now_ns(clock_id);
        x = short_work(x);
        uint64_t end = now_ns(clock_id);
        samples[i] = end - begin;
        if (samples[i] == 0) {
            ++zero;
        }
        fprintf(csv, "%s,%d,%" PRIu64 "\n", name, i, samples[i]);
    }
    fclose(csv);
    g_sink ^= x;

    uint64_t sorted[CLOCK_TRIALS];
    memcpy(sorted, samples, sizeof(sorted));
    uint64_t med = median_u64(sorted, CLOCK_TRIALS);
    uint64_t p95 = percentile_u64(sorted, CLOCK_TRIALS, 0.95);
    uint64_t max = sorted[CLOCK_TRIALS - 1];
    printf("CLOCK %-9s res_ns=%" PRIu64 " single_median_ns=%" PRIu64
           " p95_ns=%" PRIu64 " max_ns=%" PRIu64
           " zero_reads=%" PRIu64 "/%d (%.2f%%)\n",
           name, resolution_ns(clock_id), med, p95, max, zero,
           CLOCK_TRIALS, 100.0 * (double)zero / CLOCK_TRIALS);
    free(samples);
}

static void clock_batch(clockid_t clock_id, const char *name, const char *dir)
{
    static const int batch_sizes[] = {1000, 20000, 200000};
    uint64_t x = 0xabcdef0123456789ULL;
    char filename[128];
    FILE *csv;

    snprintf(filename, sizeof(filename), "clock_batch_%s.csv", name);
    csv = open_csv(dir, filename, "clock,batch_size,round,operations,elapsed_ns,ns_per_op");
    for (size_t b = 0; b < sizeof(batch_sizes) / sizeof(batch_sizes[0]); ++b) {
        int ops = batch_sizes[b];
        uint64_t elapsed[CLOCK_ROUNDS];
        for (int r = 0; r < CLOCK_ROUNDS; ++r) {
            uint64_t begin = now_ns(clock_id);
            for (int j = 0; j < ops; ++j) {
                x = short_work(x);
            }
            uint64_t end = now_ns(clock_id);
            elapsed[r] = end - begin;
            fprintf(csv, "%s,%d,%d,%d,%" PRIu64 ",%.6f\n", name, ops, r, ops,
                    elapsed[r], (double)elapsed[r] / ops);
        }
        uint64_t sorted[CLOCK_ROUNDS];
        memcpy(sorted, elapsed, sizeof(sorted));
        uint64_t med = median_u64(sorted, CLOCK_ROUNDS);
        printf("CLOCK %-9s batch_ops=%6d median_total_ns=%" PRIu64
               " median_ns_per_op=%.6f\n",
               name, ops, med, (double)med / ops);
    }
    fclose(csv);
    g_sink ^= x;
}

static void run_clocks(const char *dir)
{
    clock_one(CLOCK_MONOTONIC, "highres", dir);
    clock_one(CLOCK_MONOTONIC_COARSE, "coarse", dir);
    clock_batch(CLOCK_MONOTONIC, "highres", dir);
    clock_batch(CLOCK_MONOTONIC_COARSE, "coarse", dir);
}

/* ---------- 4. noise neighbor and affinity ---------- */

static atomic_int g_stop_burner;

static void *burner_main(void *arg)
{
    int cpu = *(int *)arg;
    cpu_set_t set;
    CPU_ZERO(&set);
    CPU_SET(cpu, &set);
    (void)pthread_setaffinity_np(pthread_self(), sizeof(set), &set);

    uint64_t x = 0x243f6a8885a308d3ULL;
    while (!atomic_load_explicit(&g_stop_burner, memory_order_relaxed)) {
        for (int i = 0; i < 200000; ++i) {
            x = mix(x);
        }
    }
    g_burner_sink = x;
    return NULL;
}

static uint64_t phase_median(uint64_t *values, size_t n,
                             uint64_t *min_out, uint64_t *max_out)
{
    uint64_t sorted[NOISE_NEIGHBOR > NOISE_BASELINE ?
                    NOISE_NEIGHBOR : NOISE_BASELINE];
    memcpy(sorted, values, n * sizeof(values[0]));
    uint64_t med = median_u64(sorted, n);
    *min_out = sorted[0];
    *max_out = sorted[n - 1];
    return med;
}

static void report_phase(const char *phase, uint64_t *values, size_t n,
                         const struct rusage *before,
                         const struct rusage *after)
{
    uint64_t min, max;
    uint64_t med = phase_median(values, n, &min, &max);
    long voluntary = after->ru_nvcsw - before->ru_nvcsw;
    long involuntary = after->ru_nivcsw - before->ru_nivcsw;
    printf("NOISE %-8s rounds=%zu median_ns_per_element=%.6f "
           "min=%.6f max=%.6f voluntary_csw=%ld involuntary_csw=%ld\n",
           phase, n, (double)med / (double)NOISE_N,
           (double)min / (double)NOISE_N, (double)max / (double)NOISE_N,
           voluntary, involuntary);
}

static void run_noise(const char *dir)
{
    uint64_t *a = make_array((size_t)NOISE_N);
    cpu_set_t allowed;
    int cpu = -1;
    int pin_ok = 0;
    FILE *csv = open_csv(dir, "noise.csv",
                         "phase,round,elements,elapsed_ns,ns_per_element,checksum");

    CPU_ZERO(&allowed);
    if (sched_getaffinity(0, sizeof(allowed), &allowed) == 0) {
        for (int c = 0; c < CPU_SETSIZE; ++c) {
            if (CPU_ISSET(c, &allowed)) {
                if (cpu < 0) {
                    cpu = c;
                }
                printf("NOISE allowed_cpu=%d", c);
                break;
            }
        }
        for (int c = cpu + 1; c < CPU_SETSIZE; ++c) {
            if (CPU_ISSET(c, &allowed)) {
                printf(",%d", c);
            }
        }
        printf("\n");
    }
    if (cpu >= 0) {
        cpu_set_t self;
        CPU_ZERO(&self);
        CPU_SET(cpu, &self);
        if (sched_setaffinity(0, sizeof(self), &self) == 0) {
            pin_ok = 1;
            printf("NOISE pinned_cpu=%d\n", cpu);
        }
    }
    if (!pin_ok) {
        printf("NOISE pin_unavailable=1 running_unpinned=1\n");
    }

    int total = pin_ok ? (NOISE_BASELINE + NOISE_NEIGHBOR + NOISE_RECOVERY)
                       : NOISE_BASELINE;
    uint64_t *elapsed = calloc((size_t)total, sizeof(*elapsed));
    if (elapsed == NULL) {
        die("calloc noise elapsed");
    }

    uint64_t expected = 0;
    int idx = 0;
    struct rusage ru_before, ru_after;
    pthread_t burner;
    int burner_started = 0;

    getrusage(RUSAGE_SELF, &ru_before);
    for (int r = 0; r < NOISE_BASELINE; ++r, ++idx) {
        uint64_t begin = now_ns(CLOCK_MONOTONIC);
        uint64_t checksum = array_sum(a, (size_t)NOISE_N);
        uint64_t end = now_ns(CLOCK_MONOTONIC);
        if (r == 0) {
            expected = checksum;
        } else if (checksum != expected) {
            die("noise checksum mismatch");
        }
        elapsed[idx] = end - begin;
        fprintf(csv, "%s,%d,%" PRIu64 ",%" PRIu64 ",%.6f,%" PRIu64 "\n",
                pin_ok ? "baseline" : "unpinned", r, NOISE_N, elapsed[idx],
                (double)elapsed[idx] / (double)NOISE_N, checksum);
    }
    getrusage(RUSAGE_SELF, &ru_after);
    report_phase(pin_ok ? "baseline" : "unpinned", elapsed, NOISE_BASELINE,
                 &ru_before, &ru_after);

    if (pin_ok) {
        atomic_store_explicit(&g_stop_burner, 0, memory_order_relaxed);
        if (pthread_create(&burner, NULL, burner_main, &cpu) != 0) {
            die("pthread_create burner");
        }
        burner_started = 1;
        usleep(20000);

        getrusage(RUSAGE_SELF, &ru_before);
        for (int r = 0; r < NOISE_NEIGHBOR; ++r, ++idx) {
            uint64_t begin = now_ns(CLOCK_MONOTONIC);
            uint64_t checksum = array_sum(a, (size_t)NOISE_N);
            uint64_t end = now_ns(CLOCK_MONOTONIC);
            if (checksum != expected) {
                die("neighbor checksum mismatch");
            }
            elapsed[idx] = end - begin;
            fprintf(csv, "neighbor,%d,%" PRIu64 ",%" PRIu64 ",%.6f,%" PRIu64 "\n",
                    r, NOISE_N, elapsed[idx],
                    (double)elapsed[idx] / (double)NOISE_N, checksum);
        }
        getrusage(RUSAGE_SELF, &ru_after);
        report_phase("neighbor", elapsed + NOISE_BASELINE, NOISE_NEIGHBOR,
                     &ru_before, &ru_after);

        atomic_store_explicit(&g_stop_burner, 1, memory_order_relaxed);
        pthread_join(burner, NULL);
        burner_started = 0;
        g_sink ^= g_burner_sink;

        getrusage(RUSAGE_SELF, &ru_before);
        for (int r = 0; r < NOISE_RECOVERY; ++r, ++idx) {
            uint64_t begin = now_ns(CLOCK_MONOTONIC);
            uint64_t checksum = array_sum(a, (size_t)NOISE_N);
            uint64_t end = now_ns(CLOCK_MONOTONIC);
            if (checksum != expected) {
                die("recovery checksum mismatch");
            }
            elapsed[idx] = end - begin;
            fprintf(csv, "recovery,%d,%" PRIu64 ",%" PRIu64 ",%.6f,%" PRIu64 "\n",
                    r, NOISE_N, elapsed[idx],
                    (double)elapsed[idx] / (double)NOISE_N, checksum);
        }
        getrusage(RUSAGE_SELF, &ru_after);
        report_phase("recovery",
                     elapsed + NOISE_BASELINE + NOISE_NEIGHBOR,
                     NOISE_RECOVERY, &ru_before, &ru_after);
    }

    if (burner_started) {
        atomic_store_explicit(&g_stop_burner, 1, memory_order_relaxed);
        pthread_join(burner, NULL);
    }
    fclose(csv);
    free(elapsed);
    free(a);
}

int main(int argc, char **argv)
{
    const char *dir = argc > 1 ? argv[1] : "results/raw";
    printf("BENCH iterations opt=%" PRIu64 " warm_n=%" PRIu64
           " clock_trials=%d clock_batch_sizes=1000,20000,200000 noise_n=%"
           PRIu64 "\n",
           OPT_N, WARM_N, CLOCK_TRIALS, NOISE_N);
    run_opt(dir);
    run_warmup(dir);
    run_clocks(dir);
    run_noise(dir);
    printf("BENCH complete sink=%" PRIu64 " volatile=%" PRIu64 "\n",
           g_sink, g_volatile_sink);
    return 0;
}
