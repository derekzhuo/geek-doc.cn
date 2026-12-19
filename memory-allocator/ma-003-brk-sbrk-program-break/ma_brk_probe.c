#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <fcntl.h>
#include <inttypes.h>
#include <malloc.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

#ifndef SYS_brk
#error "This experiment needs the Linux brk syscall number"
#endif

#define MAX_CHECKS 32
#define SMALL_COUNT 64

struct check {
    const char *name;
    int passed;
};

enum mapping_kind { MAP_OTHER, MAP_HEAP, MAP_ANON };

struct map_info {
    uintptr_t start;
    uintptr_t end;
    enum mapping_kind kind;
};

static struct check checks[MAX_CHECKS];
static int check_count;
static int failure_count;
static unsigned long break_queries;
static unsigned long break_query_mismatches;

static void record_check(const char *name, int passed)
{
    if (check_count >= MAX_CHECKS) {
        return;
    }
    checks[check_count].name = name;
    checks[check_count].passed = passed ? 1 : 0;
    if (!passed) {
        failure_count++;
    }
    check_count++;
}

static uintptr_t read_break(void)
{
    void *from_sbrk = sbrk(0);
    long from_syscall = syscall(SYS_brk, 0);

    break_queries++;
    if (from_sbrk == (void *)-1 || from_syscall < 0) {
        return UINTPTR_MAX;
    }
    if ((uintptr_t)from_sbrk != (uintptr_t)from_syscall) {
        break_query_mismatches++;
    }
    return (uintptr_t)from_syscall;
}

static int hex_digit(char c)
{
    if (c >= '0' && c <= '9') {
        return c - '0';
    }
    if (c >= 'a' && c <= 'f') {
        return c - 'a' + 10;
    }
    if (c >= 'A' && c <= 'F') {
        return c - 'A' + 10;
    }
    return -1;
}

static uintptr_t parse_hex(const char **cursor)
{
    uintptr_t value = 0;
    int digits = 0;
    int digit;

    while ((digit = hex_digit(**cursor)) >= 0) {
        value = value * 16 + (uintptr_t)digit;
        (*cursor)++;
        digits++;
    }
    return digits ? value : UINTPTR_MAX;
}

static int line_contains_heap(const char *line, size_t length)
{
    static const char marker[] = "[heap]";
    size_t marker_length = sizeof(marker) - 1;
    size_t i;

    if (length < marker_length) {
        return 0;
    }
    for (i = 0; i + marker_length <= length; i++) {
        if (memcmp(line + i, marker, marker_length) == 0) {
            return 1;
        }
    }
    return 0;
}

static int locate_mapping(uintptr_t target, struct map_info *result)
{
    char buffer[65536];
    long fd;
    ssize_t length;
    const char *cursor;
    const char *end;

    fd = syscall(SYS_openat, AT_FDCWD, "/proc/self/maps", O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        return -1;
    }
    length = syscall(SYS_read, fd, buffer, sizeof(buffer) - 1);
    syscall(SYS_close, fd);
    if (length <= 0 || (size_t)length >= sizeof(buffer) - 1) {
        return -1;
    }
    buffer[length] = '\0';
    cursor = buffer;
    end = buffer + length;

    while (cursor < end) {
        const char *line_end = memchr(cursor, '\n', (size_t)(end - cursor));
        const char *line_limit = line_end ? line_end : end;
        const char *parse = cursor;
        uintptr_t start = parse_hex(&parse);
        uintptr_t finish;
        const char *p;

        if (start == UINTPTR_MAX || parse >= line_limit || *parse != '-') {
            goto next_line;
        }
        parse++;
        finish = parse_hex(&parse);
        if (finish == UINTPTR_MAX || parse > line_limit) {
            goto next_line;
        }
        if (target >= start && target < finish) {
            result->start = start;
            result->end = finish;
            result->kind = MAP_ANON;
            if (line_contains_heap(cursor, (size_t)(line_limit - cursor))) {
                result->kind = MAP_HEAP;
            } else {
                for (p = cursor; p < line_limit; p++) {
                    if (*p == '/') {
                        result->kind = MAP_OTHER;
                        break;
                    }
                }
            }
            return 0;
        }

next_line:
        if (!line_end) {
            break;
        }
        cursor = line_end + 1;
    }
    return -1;
}

static const char *kind_name(enum mapping_kind kind)
{
    switch (kind) {
    case MAP_HEAP:
        return "heap";
    case MAP_ANON:
        return "anon";
    case MAP_OTHER:
        return "other";
    }
    return "unknown";
}

static void print_checks(const char *scenario)
{
    int i;

    for (i = 0; i < check_count; i++) {
        printf("CHECK scenario=%s name=%s result=%s\n", scenario,
               checks[i].name, checks[i].passed ? "PASS" : "FAIL");
    }
    printf("CHECKS scenario=%s total=%d failed=%d sbrk_queries=%lu mismatch=%lu\n",
           scenario, check_count, failure_count, break_queries,
           break_query_mismatches);
}

static int finish_scenario(const char *scenario)
{
    record_check("sbrk0_matches_raw_kernel_brk", break_query_mismatches == 0);
    print_checks(scenario);
    return failure_count ? 1 : 0;
}

static int run_direct(void)
{
    const char *scenario = "direct";
    uintptr_t base = read_break();
    void *old = sbrk(4096);
    uintptr_t grown = read_break();
    void *old_after_growth = sbrk(-4096);
    uintptr_t restored = read_break();

    record_check("initial_break_valid", base != UINTPTR_MAX);
    record_check("positive_sbrk_returns_old_break",
                 old != (void *)-1 && (uintptr_t)old == base);
    record_check("positive_sbrk_moves_break_by_4096",
                 grown != UINTPTR_MAX && grown == base + 4096);
    record_check("negative_sbrk_returns_grown_break",
                 old_after_growth != (void *)-1 &&
                 (uintptr_t)old_after_growth == grown);
    record_check("negative_sbrk_restores_initial_break",
                 restored == base);
    return finish_scenario(scenario);
}

static int run_small(void)
{
    const char *scenario = "small";
    unsigned char *pointers[SMALL_COUNT];
    uintptr_t breaks[SMALL_COUNT + 1];
    uintptr_t base = read_break();
    uintptr_t after_first;
    uintptr_t after_all;
    uintptr_t after_free;
    uintptr_t after_reuse;
    uintptr_t after_second_free;
    uintptr_t after_trim;
    int trim_result;
    struct map_info first_mapping = {0};
    int mapping_result;
    int allocation_ok = 1;
    int later_moves = 0;
    int i;

    for (i = 0; i <= SMALL_COUNT; i++) {
        breaks[i] = base;
    }
    for (i = 0; i < SMALL_COUNT; i++) {
        pointers[i] = malloc(64);
        if (!pointers[i]) {
            allocation_ok = 0;
            breaks[i + 1] = read_break();
            break;
        }
        pointers[i][0] = (unsigned char)(i + 1);
        breaks[i + 1] = read_break();
        if (i > 0 && breaks[i + 1] != breaks[i]) {
            later_moves++;
        }
    }
    after_first = breaks[1];
    after_all = breaks[SMALL_COUNT];
    mapping_result = pointers[0] ? locate_mapping((uintptr_t)pointers[0], &first_mapping) : -1;

    for (i = 0; i < SMALL_COUNT; i++) {
        free(pointers[i]);
    }
    after_free = read_break();

    for (i = 0; i < SMALL_COUNT; i++) {
        pointers[i] = malloc(64);
        if (pointers[i]) {
            pointers[i][0] = 0xA5;
        } else {
            allocation_ok = 0;
        }
    }
    after_reuse = read_break();
    for (i = 0; i < SMALL_COUNT; i++) {
        free(pointers[i]);
    }
    after_second_free = read_break();

    trim_result = malloc_trim(0);
    after_trim = read_break();

    printf("SMALL request=64 count=%d\n", SMALL_COUNT);
    printf("BREAK base=%" PRIuPTR " first=%" PRIuPTR " all=%" PRIuPTR
           " free=%" PRIuPTR " reuse=%" PRIuPTR " second_free=%" PRIuPTR
           " trim=%" PRIuPTR " trim_result=%d\n",
           base, after_first, after_all, after_free, after_reuse,
           after_second_free, after_trim, trim_result);
    printf("DELTA first_minus_base=%" PRIdPTR " all_minus_first=%" PRIdPTR
           " free_minus_all=%" PRIdPTR " reuse_minus_free=%" PRIdPTR
           " second_free_minus_reuse=%" PRIdPTR
           " trim_minus_second_free=%" PRIdPTR "\n",
           (intptr_t)(after_first - base),
           (intptr_t)(after_all - after_first),
           (intptr_t)(after_free - after_all),
           (intptr_t)(after_reuse - after_free),
           (intptr_t)(after_second_free - after_reuse),
           (intptr_t)(after_trim - after_second_free));
    printf("FIRST_POINTER mapping=%s mapping_bytes=%" PRIuPTR "\n",
           mapping_result == 0 ? kind_name(first_mapping.kind) : "unknown",
           mapping_result == 0 ? first_mapping.end - first_mapping.start : 0);
    for (i = 1; i <= SMALL_COUNT; i++) {
        printf("STEP index=%d break_delta_from_previous=%" PRIdPTR "\n", i,
               (intptr_t)(breaks[i] - breaks[i - 1]));
    }

    record_check("all_small_allocations_succeeded_and_written", allocation_ok);
    record_check("small_allocations_did_not_shrink_break", after_all >= base);
    record_check("remaining_63_allocations_did_not_move_break", later_moves == 0);
    record_check("plain_free_did_not_move_break", after_free == after_all);
    record_check("same_size_reuse_did_not_grow_break", after_reuse == after_free);
    record_check("first_small_pointer_located_in_heap",
                 mapping_result == 0 && first_mapping.kind == MAP_HEAP);
    return finish_scenario(scenario);
}

static int run_probe(size_t requested)
{
    const char *scenario = "probe";
    const size_t primer_size = 96 * 1024;
    uintptr_t cold_base = read_break();
    unsigned char *primer = malloc(primer_size);
    uintptr_t base;
    unsigned char *pointer;
    uintptr_t after_alloc;
    uintptr_t after_free;
    uintptr_t after_trim;
    int trim_result;
    struct map_info mapping = {0};
    struct map_info after_free_mapping = {0};
    struct map_info primer_after_trim_mapping = {0};
    int mapping_result;
    int after_free_mapping_result;
    int primer_after_trim_result;
    uintptr_t target_address = 0;

    if (primer) {
        primer[0] = 0x3C;
        primer[primer_size - 1] = 0xC3;
    }
    base = read_break();
    pointer = malloc(requested);
    if (pointer) {
        pointer[0] = 0x5A;
        pointer[requested - 1] = 0xA5;
    }
    after_alloc = read_break();
    target_address = (uintptr_t)pointer;
    mapping_result = pointer ? locate_mapping(target_address, &mapping) : -1;
    free(pointer);
    after_free = read_break();
    after_free_mapping_result = target_address ?
        locate_mapping(target_address, &after_free_mapping) : -1;
    trim_result = malloc_trim(0);
    after_trim = read_break();
    primer_after_trim_result = primer ?
        locate_mapping((uintptr_t)primer, &primer_after_trim_mapping) : -1;
    free(primer);

    printf("PROBE request=%zu prime_delta=%" PRIdPTR " break_delta=%" PRIdPTR
           " free_delta=%" PRIdPTR " trim_delta=%" PRIdPTR " trim_result=%d"
           " mapping=%s mapping_bytes=%" PRIuPTR " mapping_after_free=%s\n",
           requested, (intptr_t)(base - cold_base),
           (intptr_t)(after_alloc - base),
           (intptr_t)(after_free - after_alloc),
           (intptr_t)(after_trim - after_free), trim_result,
           mapping_result == 0 ? kind_name(mapping.kind) : "unknown",
           mapping_result == 0 ? mapping.end - mapping.start : 0,
           after_free_mapping_result == 0 ?
           kind_name(after_free_mapping.kind) : "absent");
    printf("PRIMER_AFTER_TRIM request=%zu mapping=%s heap_bytes=%" PRIuPTR "\n",
           requested,
           primer_after_trim_result == 0 ? kind_name(primer_after_trim_mapping.kind) : "absent",
           primer_after_trim_result == 0 ?
           primer_after_trim_mapping.end - primer_after_trim_mapping.start : 0);

    record_check("live_primer_succeeded", primer != NULL);
    record_check("large_allocation_succeeded_and_boundaries_written", pointer != NULL);
    record_check("large_pointer_mapping_located", mapping_result == 0);
    record_check("primer_remains_mapped_after_trim", primer_after_trim_result == 0);
    if (mapping_result == 0 && mapping.kind == MAP_ANON) {
        record_check("anon_target_absent_from_maps_after_free",
                     after_free_mapping_result != 0);
    }
    record_check("break_did_not_shrink_during_allocation", after_alloc >= base);
    return finish_scenario(scenario);
}

int main(int argc, char **argv)
{
    if (argc == 2 && strcmp(argv[1], "direct") == 0) {
        return run_direct();
    }
    if (argc == 2 && strcmp(argv[1], "small") == 0) {
        return run_small();
    }
    if (argc == 3 && strcmp(argv[1], "probe") == 0) {
        char *end = NULL;
        unsigned long long size = strtoull(argv[2], &end, 10);
        if (!end || *end != '\0' || size == 0 || size > (1ULL << 30)) {
            fprintf(stderr, "invalid probe size: %s\n", argv[2]);
            return 2;
        }
        return run_probe((size_t)size);
    }
    fprintf(stderr, "usage: %s direct|small|probe BYTES\n", argv[0]);
    return 2;
}
