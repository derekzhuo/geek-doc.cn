#include <errno.h>
#include <fcntl.h>
#include <malloc.h>
#include <pthread.h>
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysinfo.h>
#include <unistd.h>

#define SLOT_COUNT 32
#define SLOT_BYTES 4096
#define CHURN_ROUNDS 80
#define CHURN_SLOTS 8
#define MAX_WORKERS 160

struct worker_ctx {
    pthread_t thread;
    void *blocks[SLOT_COUNT];
    int id;
    int failed;
    int completed;
};

static pthread_barrier_t start_barrier;
static pthread_barrier_t done_barrier;
static pthread_barrier_t release_barrier;
static struct worker_ctx workers[MAX_WORKERS];
static int wave_number;

static void barrier_wait(pthread_barrier_t *barrier, const char *name) {
    int rc = pthread_barrier_wait(barrier);
    if (rc != 0 && rc != PTHREAD_BARRIER_SERIAL_THREAD) {
        fprintf(stderr, "barrier %s failed: %s\n", name, strerror(rc));
        exit(2);
    }
}

static void *worker_main(void *arg) {
    struct worker_ctx *ctx = arg;
    unsigned char pattern = (unsigned char)(ctx->id + 1);

    barrier_wait(&start_barrier, "start");

    for (int round = 0; round < CHURN_ROUNDS && !ctx->failed; ++round) {
        void *scratch[CHURN_SLOTS] = {0};
        for (int j = 0; j < CHURN_SLOTS; ++j) {
            size_t size = 128 + (size_t)((ctx->id + j) % 16) * 16;
            scratch[j] = malloc(size);
            if (scratch[j] == NULL) {
                ctx->failed = 1;
                break;
            }
            memset(scratch[j], pattern, size);
        }
        for (int j = 0; j < CHURN_SLOTS; ++j) {
            free(scratch[j]);
        }
    }

    for (int i = 0; i < SLOT_COUNT && !ctx->failed; ++i) {
        ctx->blocks[i] = malloc(SLOT_BYTES);
        if (ctx->blocks[i] == NULL) {
            ctx->failed = 1;
            break;
        }
        memset(ctx->blocks[i], pattern, SLOT_BYTES);
    }

    barrier_wait(&done_barrier, "done");
    barrier_wait(&release_barrier, "release");

    for (int i = 0; i < SLOT_COUNT; ++i) {
        free(ctx->blocks[i]);
        ctx->blocks[i] = NULL;
    }
    ctx->completed = 1;
    return NULL;
}

static int write_all(int fd, const char *buffer, size_t length) {
    while (length > 0) {
        ssize_t n = write(fd, buffer, length);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            return -1;
        }
        buffer += n;
        length -= (size_t)n;
    }
    return 0;
}

static long dump_maps(const char *path) {
    int in_fd = open("/proc/self/maps", O_RDONLY | O_CLOEXEC);
    if (in_fd < 0) {
        return -1;
    }
    int out_fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (out_fd < 0) {
        close(in_fd);
        return -1;
    }

    char buffer[32768];
    long total = 0;
    int ok = 1;
    for (;;) {
        ssize_t n = read(in_fd, buffer, sizeof(buffer));
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            ok = 0;
            break;
        }
        if (n == 0) {
            break;
        }
        if (write_all(out_fd, buffer, (size_t)n) != 0) {
            ok = 0;
            break;
        }
        total += n;
    }

    int saved_errno = errno;
    close(in_fd);
    if (close(out_fd) != 0) {
        ok = 0;
    }
    errno = saved_errno;
    return ok ? total : -1;
}

static int dump_malloc_info(const char *path) {
    FILE *stream = fopen(path, "w");
    if (stream == NULL) {
        return -1;
    }
    int rc = malloc_info(0, stream);
    if (rc != 0) {
        fclose(stream);
        return -1;
    }
    if (fclose(stream) != 0) {
        return -1;
    }
    return 0;
}

static void print_stats(const char *mode, int round, const char *phase,
                        const char *label, int threads, size_t held_blocks,
                        size_t held_requested) {
    printf("ROUND mode=%s round=%d phase=%s label=%s threads=%d "
           "held_blocks=%zu held_requested=%zu\n",
           mode, round, phase, label, threads, held_blocks, held_requested);
    malloc_stats();
    fflush(stdout);
    fflush(stderr);
}

static int run_wave(const char *mode, int threads, int capture_evidence,
                    const char *maps_path, const char *info_path,
                    int *failures) {
    ++wave_number;
    int round = wave_number;
    int failures_before_wave = *failures;
    int rc;

    rc = pthread_barrier_init(&start_barrier, NULL, (unsigned)threads + 1);
    if (rc != 0) return rc;
    rc = pthread_barrier_init(&done_barrier, NULL, (unsigned)threads + 1);
    if (rc != 0) return rc;
    rc = pthread_barrier_init(&release_barrier, NULL, (unsigned)threads + 1);
    if (rc != 0) return rc;

    for (int i = 0; i < threads; ++i) {
        memset(&workers[i], 0, sizeof(workers[i]));
        workers[i].id = i;
        rc = pthread_create(&workers[i].thread, NULL, worker_main, &workers[i]);
        if (rc != 0) {
            fprintf(stderr, "pthread_create worker=%d failed: %s\n", i,
                    strerror(rc));
            exit(2);
        }
    }

    barrier_wait(&start_barrier, "start-main");
    barrier_wait(&done_barrier, "done-main");

    size_t held_blocks = 0;
    size_t held_requested = 0;
    for (int i = 0; i < threads; ++i) {
        unsigned char expected = (unsigned char)(i + 1);
        for (int j = 0; j < SLOT_COUNT; ++j) {
            unsigned char *block = workers[i].blocks[j];
            if (block == NULL) {
                continue;
            }
            ++held_blocks;
            held_requested += SLOT_BYTES;
            if (block[0] != expected) {
                ++*failures;
                workers[i].failed = 1;
            }
        }
        if (workers[i].failed) {
            ++*failures;
        }
    }

    char label[32];
    snprintf(label, sizeof(label), "wave_%d", threads);
    print_stats(mode, round, "active", label, threads, held_blocks,
                held_requested);

    if (capture_evidence) {
        long maps_bytes = dump_maps(maps_path);
        printf("MAPS mode=%s round=%d path=%s bytes=%ld\n", mode, round,
               maps_path, maps_bytes);
        if (maps_bytes < 0) {
            ++*failures;
        }
        int info_rc = dump_malloc_info(info_path);
        printf("MALLOC_INFO mode=%s round=%d path=%s rc=%d\n", mode, round,
               info_path, info_rc);
        if (info_rc != 0) {
            ++*failures;
        }
        fflush(stdout);
    }

    printf("ROUND_END mode=%s round=%d phase=active\n", mode, round);
    fflush(stdout);
    barrier_wait(&release_barrier, "release-main");

    for (int i = 0; i < threads; ++i) {
        rc = pthread_join(workers[i].thread, NULL);
        if (rc != 0) {
            fprintf(stderr, "pthread_join worker=%d failed: %s\n", i,
                    strerror(rc));
            ++*failures;
        }
        if (!workers[i].completed) {
            ++*failures;
        }
    }

    print_stats(mode, round, "joined", label, threads, 0, 0);
    printf("WAVE_RESULT mode=%s round=%d threads=%d new_failures=%d\n",
           mode, round, threads, *failures - failures_before_wave);

    pthread_barrier_destroy(&start_barrier);
    pthread_barrier_destroy(&done_barrier);
    pthread_barrier_destroy(&release_barrier);
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 4) {
        fprintf(stderr, "usage: %s <mode> <maps-output> <malloc-info-output>\n",
                argv[0]);
        return 2;
    }

    setvbuf(stdout, NULL, _IONBF, 0);
    setvbuf(stderr, NULL, _IONBF, 0);

    const char *mode = argv[1];
    const char *maps_path = argv[2];
    const char *info_path = argv[3];
    const char *arena_max = getenv("MALLOC_ARENA_MAX");
    cpu_set_t affinity;
    CPU_ZERO(&affinity);
    int affinity_rc = sched_getaffinity(0, sizeof(affinity), &affinity);

    printf("RUN_BEGIN mode=%s pid=%ld sizeof_long=%zu\n", mode,
           (long)getpid(), sizeof(long));
    printf("cpu_online=%d cpu_configured=%d affinity_cpus=%d\n",
           get_nprocs(), get_nprocs_conf(),
           affinity_rc == 0 ? CPU_COUNT(&affinity) : -1);
    printf("page_size=%ld slot_count=%d slot_bytes=%d churn_rounds=%d\n",
           sysconf(_SC_PAGESIZE), SLOT_COUNT, SLOT_BYTES, CHURN_ROUNDS);
    printf("MALLOC_ARENA_MAX=%s\n", arena_max == NULL ? "unset" : arena_max);

    int failures = 0;
    unsigned char *main_hold = malloc(SLOT_BYTES);
    if (main_hold == NULL) {
        fprintf(stderr, "main allocation failed\n");
        return 1;
    }
    memset(main_hold, 0x5A, SLOT_BYTES);

    print_stats(mode, 0, "baseline", "baseline", 0, 1, SLOT_BYTES);

    const int waves[] = {4, 8, 24, 110};
    const int wave_count = (int)(sizeof(waves) / sizeof(waves[0]));
    int total_worker_runs = 0;
    for (int i = 0; i < wave_count; ++i) {
        total_worker_runs += waves[i];
        run_wave(mode, waves[i], i == wave_count - 1, maps_path, info_path,
                 &failures);
    }

    if (main_hold[0] != 0x5A) {
        ++failures;
    }
    free(main_hold);

    printf("SUMMARY mode=%s waves=%d worker_runs=%d held_pointer_checks=%d "
           "failures=%d\n",
           mode, wave_count, total_worker_runs,
           total_worker_runs * SLOT_COUNT, failures);
    printf("RUN_END mode=%s result=%s\n", mode, failures == 0 ? "PASS" : "FAIL");
    return failures == 0 ? 0 : 1;
}
