#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <errno.h>
#include <fcntl.h>
#include <malloc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define INTERNAL_N 20000
#define INTERNAL_REQ 41
#define EXTERNAL_N 2048
#define EXTERNAL_REQ 2048
#define BIG_REQ (256 * 1024)

static unsigned char g_sink;
static char g_stdout_buffer[65536];

struct memory_snapshot {
    struct mallinfo2 info;
    long vm_size_kb;
    long vm_rss_kb;
};

static void touch_allocation(void *ptr, size_t size) {
    memset(ptr, 0x5a, size);
    g_sink ^= ((volatile unsigned char *)ptr)[size - 1];
}

static long read_status_kb(const char *field) {
    char buffer[16384];
    int fd = open("/proc/self/status", O_RDONLY);
    if (fd < 0) {
        return -1;
    }
    ssize_t length = read(fd, buffer, sizeof(buffer) - 1);
    close(fd);
    if (length <= 0) {
        return -1;
    }
    buffer[length] = '\0';

    const char *position = strstr(buffer, field);
    if (position == NULL) {
        return -1;
    }
    position = strchr(position, ':');
    if (position == NULL) {
        return -1;
    }
    position++;
    while (*position == ' ' || *position == '\t') {
        position++;
    }
    errno = 0;
    char *end = NULL;
    long value = strtol(position, &end, 10);
    if (errno != 0 || end == position) {
        return -1;
    }
    return value;
}

static void take_snapshot(struct memory_snapshot *snapshot) {
    snapshot->info = mallinfo2();
    snapshot->vm_size_kb = read_status_kb("VmSize");
    snapshot->vm_rss_kb = read_status_kb("VmRSS");
}

static size_t sum_usable(void *const *blocks, int count, size_t *requested) {
    size_t usable = 0;
    size_t request_bytes = 0;
    for (int i = 0; i < count; i++) {
        if (blocks[i] != NULL) {
            request_bytes += EXTERNAL_REQ;
            usable += malloc_usable_size((void *)blocks[i]);
        }
    }
    if (requested != NULL) {
        *requested = request_bytes;
    }
    return usable;
}

static size_t internal_usable_sum(void **blocks, int count, size_t *requested) {
    size_t usable = 0;
    for (int i = 0; i < count; i++) {
        usable += malloc_usable_size(blocks[i]);
    }
    if (requested != NULL) {
        *requested = (size_t)count * INTERNAL_REQ;
    }
    return usable;
}

static size_t hole_bytes(const struct memory_snapshot *snapshot) {
    if (snapshot->info.fordblks < snapshot->info.keepcost) {
        return 0;
    }
    return snapshot->info.fordblks - snapshot->info.keepcost;
}

static void print_snapshot(const char *scenario, const char *phase, int live_blocks,
                           size_t requested, size_t usable, size_t big_request,
                           size_t big_usable, const struct memory_snapshot *snapshot,
                           int hole_valid) {
    const struct mallinfo2 *m = &snapshot->info;
    size_t holes = hole_valid ? hole_bytes(snapshot) : 0;

    printf("  %-12s live=%-5d req=%-9zu usable=%-9zu tail=%-8zu\n",
           phase, live_blocks, requested, usable,
           usable >= requested ? usable - requested : 0);
    if (hole_valid) {
        printf("    arena=%zu uord=%zu ford=%zu hole=%zu top=%zu chunks=%zu\n",
               m->arena, m->uordblks, m->fordblks, holes, m->keepcost,
               m->ordblks);
    } else {
        printf("    arena=%zu uord=%zu ford=%zu top=%zu chunks=%zu fastblocks=%zu fastbytes=%zu\n",
               m->arena, m->uordblks, m->fordblks, m->keepcost, m->ordblks,
               m->smblks, m->fsmblks);
    }
    printf("    rss_kb=%ld vmsize_kb=%ld mmap_blocks=%zu mmap_bytes=%zu\n",
           snapshot->vm_rss_kb, snapshot->vm_size_kb, m->hblks, m->hblkhd);

    printf("CSV,%s,%s,%d,%zu,%zu,%zu,%zu,%zu,%zu,%zu,%zu,%zu,%zu,%zu,%zu,%zu,%zu,%ld,%ld\n",
           scenario, phase, live_blocks, requested, usable, big_request, big_usable,
           m->arena, m->uordblks, m->fordblks, hole_valid ? holes : 0,
           m->keepcost, m->ordblks, m->smblks, m->fsmblks, m->hblks,
           m->hblkhd, snapshot->vm_rss_kb, snapshot->vm_size_kb);
}

static void fail(const char *message) {
    fprintf(stderr, "FAIL: %s\n", message);
    exit(1);
}

static void check(int condition, const char *name) {
    if (!condition) {
        fail(name);
    }
    printf("CHECK %s PASS\n", name);
}

static void *allocate_block(size_t size) {
    void *ptr = malloc(size);
    if (ptr == NULL) {
        fail("malloc returned NULL");
    }
    touch_allocation(ptr, size);
    return ptr;
}

static void run_internal(void) {
    struct memory_snapshot snapshot;
    void **blocks = malloc((size_t)INTERNAL_N * sizeof(*blocks));
    if (blocks == NULL) {
        fail("pointer array allocation failed");
    }

    take_snapshot(&snapshot);
    print_snapshot("internal", "warm", 0, 0, 0, 0, 0, &snapshot, 0);

    size_t first_usable = 0;
    for (int i = 0; i < INTERNAL_N; i++) {
        blocks[i] = allocate_block(INTERNAL_REQ);
        size_t usable = malloc_usable_size(blocks[i]);
        if (i == 0) {
            first_usable = usable;
        }
    }

    size_t requested = 0;
    size_t usable = internal_usable_sum(blocks, INTERNAL_N, &requested);
    take_snapshot(&snapshot);
    print_snapshot("internal", "allocated", INTERNAL_N, requested, usable,
                   0, 0, &snapshot, 0);
    printf("  per_block request=%d usable=%zu tail=%zu waste_ratio=%.2f%%\n",
           INTERNAL_REQ, first_usable, first_usable - INTERNAL_REQ,
           100.0 * (double)(first_usable - INTERNAL_REQ) / (double)first_usable);

    check(first_usable > INTERNAL_REQ, "internal_usable_gt_request");
    check(usable - requested == (size_t)INTERNAL_N * (first_usable - INTERNAL_REQ),
          "internal_tail_sum_matches_blocks");
    check(snapshot.vm_rss_kb > 0, "internal_rss_readable");

    for (int i = 0; i < INTERNAL_N; i++) {
        free(blocks[i]);
    }
    take_snapshot(&snapshot);
    print_snapshot("internal", "after_free", 0, 0, 0, 0, 0, &snapshot, 0);

    free(blocks);
}

static void run_external(int grouped, int xml_only) {
    const char *scenario = grouped ? "grouped" : "interleaved";
    struct memory_snapshot snapshot;
    void **blocks = malloc((size_t)EXTERNAL_N * sizeof(*blocks));
    if (blocks == NULL) {
        fail("pointer array allocation failed");
    }

    if (!xml_only) {
        take_snapshot(&snapshot);
        print_snapshot(scenario, "warm", 0, 0, 0, 0, 0, &snapshot, 1);
    }

    for (int i = 0; i < EXTERNAL_N; i++) {
        blocks[i] = allocate_block(EXTERNAL_REQ);
    }

    if (!xml_only) {
        size_t requested = 0;
        size_t usable = sum_usable(blocks, EXTERNAL_N, &requested);
        take_snapshot(&snapshot);
        print_snapshot(scenario, "all_live", EXTERNAL_N, requested, usable,
                       0, 0, &snapshot, 1);
    }

    if (grouped) {
        for (int i = 0; i < EXTERNAL_N / 2; i++) {
            free(blocks[i]);
            blocks[i] = NULL;
        }
    } else {
        for (int i = 0; i < EXTERNAL_N; i += 2) {
            free(blocks[i]);
            blocks[i] = NULL;
        }
    }

    if (xml_only) {
        malloc_info(0, stdout);
        for (int i = 0; i < EXTERNAL_N; i++) {
            free(blocks[i]);
        }
        free(blocks);
        return;
    }

    size_t requested = 0;
    size_t usable = sum_usable(blocks, EXTERNAL_N, &requested);
    take_snapshot(&snapshot);
    print_snapshot(scenario, "after_release", EXTERNAL_N / 2, requested, usable,
                   0, 0, &snapshot, 1);

    size_t arena_before = snapshot.info.arena;
    size_t holes_before = hole_bytes(&snapshot);
    size_t chunks_before = snapshot.info.ordblks;
    check(holes_before > BIG_REQ, "released_total_holes_exceed_big_request");

    void *big = allocate_block(BIG_REQ);
    size_t big_usable = malloc_usable_size(big);
    take_snapshot(&snapshot);
    size_t requested_after = 0;
    size_t usable_after = sum_usable(blocks, EXTERNAL_N,
                                     &requested_after);
    print_snapshot(scenario, "after_big", EXTERNAL_N / 2, requested_after,
                   usable_after, BIG_REQ, big_usable, &snapshot, 1);
    printf("  big_usable=%zu arena_delta=%lld hole_delta=%lld chunks_before=%zu chunks_after=%zu\n",
           big_usable,
           (long long)snapshot.info.arena - (long long)arena_before,
           (long long)hole_bytes(&snapshot) - (long long)holes_before,
           chunks_before, snapshot.info.ordblks);

    check(snapshot.info.hblks == 0, "big_request_stays_on_heap");
    if (grouped) {
        check(snapshot.info.arena == arena_before, "grouped_big_reuses_coalesced_hole");
        check(hole_bytes(&snapshot) < holes_before, "grouped_hole_shrinks_after_big");
        check(snapshot.info.ordblks <= 3, "grouped_few_free_chunks");
    } else {
        check(snapshot.info.arena > arena_before, "interleaved_big_extends_arena");
        check(hole_bytes(&snapshot) == holes_before, "interleaved_holes_untouched_by_big");
        check(snapshot.info.ordblks > EXTERNAL_N / 4, "interleaved_many_free_chunks");
    }

    free(big);
    for (int i = 0; i < EXTERNAL_N; i++) {
        free(blocks[i]);
    }
    free(blocks);
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: %s internal|interleaved|grouped|xml-interleaved|xml-grouped\n",
                argv[0]);
        return 2;
    }

    int xml_only = strncmp(argv[1], "xml-", 4) == 0;
    setvbuf(stdout, g_stdout_buffer, _IOFBF, sizeof(g_stdout_buffer));
    if (!xml_only) {
        printf("malloc fragmentation probe: glibc malloc, single thread\n");
        fflush(stdout);
    }

    /* 固定 mmap 阈值，确保 256 KiB 对照请求走堆，而不是独立匿名映射。 */
    if (mallopt(M_MMAP_THRESHOLD, 8 * 1024 * 1024) != 1) {
        fail("mallopt(M_MMAP_THRESHOLD) failed");
    }

    if (strcmp(argv[1], "internal") == 0) {
        run_internal();
    } else if (strcmp(argv[1], "interleaved") == 0) {
        run_external(0, 0);
    } else if (strcmp(argv[1], "grouped") == 0) {
        run_external(1, 0);
    } else if (strcmp(argv[1], "xml-interleaved") == 0) {
        run_external(0, 1);
    } else if (strcmp(argv[1], "xml-grouped") == 0) {
        run_external(1, 1);
    } else {
        fprintf(stderr, "unknown mode: %s\n", argv[1]);
        return 2;
    }

    if (!xml_only) {
        printf("ALL_%s_CHECKS_PASSED\n", argv[1]);
        fflush(stdout);
    }
    return 0;
}
