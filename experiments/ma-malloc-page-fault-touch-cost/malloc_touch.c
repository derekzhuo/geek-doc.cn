#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

#ifndef BUFFER_MIB
#define BUFFER_MIB 64
#endif

struct proc_stat {
    unsigned long minor;
    unsigned long major;
};

struct proc_statm {
    unsigned long size_pages;
    unsigned long resident_pages;
};

static uint64_t now_ns(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        perror("clock_gettime");
        exit(2);
    }
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static int read_file(const char *path, char *buf, size_t capacity) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return -1;
    ssize_t n = read(fd, buf, capacity - 1);
    int saved = errno;
    close(fd);
    errno = saved;
    if (n <= 0) return -1;
    buf[n] = '\0';
    return 0;
}

static struct proc_stat read_proc_stat(void) {
    char buf[4096];
    struct proc_stat out = {0, 0};
    if (read_file("/proc/self/stat", buf, sizeof(buf)) != 0) {
        perror("read /proc/self/stat");
        exit(2);
    }
    char *p = strrchr(buf, ')');
    if (!p) exit(2);
    p += 2;
    int field = 3;
    char *save = NULL;
    for (char *tok = strtok_r(p, " ", &save); tok;
         tok = strtok_r(NULL, " ", &save), ++field) {
        if (field == 10) out.minor = strtoul(tok, NULL, 10);
        if (field == 12) out.major = strtoul(tok, NULL, 10);
    }
    return out;
}

static struct proc_statm read_proc_statm(void) {
    char buf[1024];
    struct proc_statm out = {0, 0};
    if (read_file("/proc/self/statm", buf, sizeof(buf)) != 0) {
        perror("read /proc/self/statm");
        exit(2);
    }
    if (sscanf(buf, "%lu %lu", &out.size_pages, &out.resident_pages) != 2) {
        exit(2);
    }
    return out;
}

static unsigned long read_anon_huge_kb(void) {
    char buf[16384];
    if (read_file("/proc/self/smaps_rollup", buf, sizeof(buf)) != 0) return 0;
    const char *key = "AnonHugePages:";
    char *p = strstr(buf, key);
    if (!p) return 0;
    return strtoul(p + strlen(key), NULL, 10);
}

static unsigned long checksum(const unsigned char *p, size_t size) {
    unsigned long sum = 0;
    for (size_t i = 0; i < size; ++i) sum = (sum + p[i]) & 0xffffu;
    return sum;
}

static int same_scenario(const char *value, const char *expected) {
    return strcmp(value, expected) == 0;
}

int main(int argc, char **argv) {
    if (argc != 3 ||
        !(same_scenario(argv[1], "malloc") || same_scenario(argv[1], "memset") ||
          same_scenario(argv[1], "page")) ||
        !(same_scenario(argv[2], "default") || same_scenario(argv[2], "nohuge"))) {
        fprintf(stderr, "usage: %s <malloc|memset|page> <default|nohuge>\n", argv[0]);
        return 2;
    }

    const char *scenario = argv[1];
    const int nohuge = same_scenario(argv[2], "nohuge");
    const size_t size = (size_t)BUFFER_MIB * 1024 * 1024;
    const long page_size_l = sysconf(_SC_PAGESIZE);
    if (page_size_l <= 0) return 2;
    const size_t page_size = (size_t)page_size_l;

    void *warmup = malloc(16);
    if (!warmup) return 2;
    free(warmup);

    (void)read_proc_stat();
    (void)read_proc_statm();
    (void)read_anon_huge_kb();

    struct proc_stat st0 = read_proc_stat();
    struct proc_statm m0 = read_proc_statm();

    uint64_t t0 = now_ns();
    unsigned char *p = malloc(size);
    uint64_t t1 = now_ns();
    if (!p) {
        perror("malloc");
        return 2;
    }
    size_t usable = malloc_usable_size(p);

    if (nohuge) {
        uintptr_t start = (uintptr_t)p & ~((uintptr_t)page_size - 1);
        uintptr_t end = ((uintptr_t)p + size + page_size - 1) &
                        ~((uintptr_t)page_size - 1);
        if (madvise((void *)start, end - start, MADV_NOHUGEPAGE) != 0) {
            perror("madvise MADV_NOHUGEPAGE");
            free(p);
            return 2;
        }
    }

    struct proc_stat st1 = read_proc_stat();
    struct proc_statm m1 = read_proc_statm();
    uint64_t t2 = now_ns();

    if (same_scenario(scenario, "memset")) {
        memset(p, 0x5a, size);
    } else if (same_scenario(scenario, "page")) {
        volatile unsigned char *vp = p;
        for (size_t offset = 0; offset < size; offset += page_size) {
            vp[offset] = (unsigned char)(offset / page_size);
        }
    }

    uint64_t t3 = now_ns();
    struct proc_stat st2 = read_proc_stat();
    struct proc_statm m2 = read_proc_statm();
    unsigned long anon_huge_kb = read_anon_huge_kb();

    unsigned long sum = 0;
    if (!same_scenario(scenario, "malloc")) sum = checksum(p, size);

    unsigned long alloc_minor = st1.minor - st0.minor;
    unsigned long touch_minor = st2.minor - st1.minor;
    unsigned long total_minor = st2.minor - st0.minor;
    unsigned long total_major = st2.major - st0.major;
    long size_delta = (long)m2.size_pages - (long)m0.size_pages;
    long alloc_rss_delta = (long)m1.resident_pages - (long)m0.resident_pages;
    long touch_rss_delta = (long)m2.resident_pages - (long)m1.resident_pages;
    long rss_delta = (long)m2.resident_pages - (long)m0.resident_pages;
    double malloc_ms = (double)(t1 - t0) / 1e6;
    double touch_ms = (double)(t3 - t2) / 1e6;

    printf("RESULT scenario=%s thp=%s buffer_mib=%d page_bytes=%zu usable_bytes=%zu "
           "malloc_ms=%.6f touch_ms=%.6f alloc_minor=%lu touch_minor=%lu "
           "total_minor=%lu total_major=%lu size_delta_pages=%ld "
           "alloc_rss_delta_pages=%ld touch_rss_delta_pages=%ld rss_delta_pages=%ld "
           "anon_huge_kb=%lu checksum=%lu\n",
           scenario, nohuge ? "nohuge" : "default", BUFFER_MIB, page_size, usable,
           malloc_ms, touch_ms, alloc_minor, touch_minor, total_minor, total_major,
           size_delta, alloc_rss_delta, touch_rss_delta, rss_delta, anon_huge_kb, sum);

    int failed = 0;
    if (size_delta < (long)(size / page_size)) failed = 1;
    if (!same_scenario(scenario, "malloc")) {
        if (touch_minor == 0) failed = 1;
        if (rss_delta < (long)(size / page_size) / 2) failed = 1;
    } else {
        if (touch_minor != 0 || touch_rss_delta != 0) failed = 1;
    }
    if (total_major != 0) failed = 1;

    free(p);
    struct proc_statm m3 = read_proc_statm();
    printf("AFTER_FREE scenario=%s size_pages=%lu baseline_size_pages=%lu "
           "rss_pages=%lu baseline_rss_pages=%lu\n",
           scenario, m3.size_pages, m0.size_pages, m3.resident_pages,
           m0.resident_pages);
    printf("CHECK scenario=%s result=%s\n", scenario, failed ? "FAIL" : "PASS");
    return failed;
}
