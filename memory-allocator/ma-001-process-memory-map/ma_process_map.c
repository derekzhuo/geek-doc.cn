#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <unistd.h>

#define SMALL_BYTES 128u
#define LARGE_BYTES (8u * 1024u * 1024u)
#define MAPS_CAP (256u * 1024u)
#define PROC_CAP (32u * 1024u)
#define NREGIONS 4

static char maps_buf[MAPS_CAP];
static char status_buf[PROC_CAP];
static char rollup_buf[PROC_CAP];
static unsigned long g_sink;
static int g_checks;
static int g_failures;

enum {
    KIND_NONE = 0,
    KIND_HEAP,
    KIND_STACK,
    KIND_FILE,
    KIND_ANONYMOUS
};

struct region {
    int found;
    uintptr_t start;
    uintptr_t end;
    char perms[5];
    int kind;
};

struct metrics {
    unsigned long long vmsize;
    unsigned long long vmrss;
    unsigned long long rss_anon;
    unsigned long long vmdata;
    unsigned long long vmstk;
    unsigned long long vmexe;
    unsigned long long rollup_rss;
    unsigned long long pss;
    unsigned long long anonymous;
    unsigned long long private_dirty;
    unsigned long long heap_kb;
    unsigned long long stack_kb;
    unsigned long long vma_count;
    struct region regions[NREGIONS];
};

static void out_n(const char *s, size_t len)
{
    while (len > 0) {
        ssize_t n = write(STDOUT_FILENO, s, len);
        if (n > 0) {
            s += (size_t)n;
            len -= (size_t)n;
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else {
            _exit(2);
        }
    }
}

static void out(const char *s)
{
    out_n(s, strlen(s));
}

static void out_u64(unsigned long long value)
{
    char digits[32];
    size_t n = 0;

    if (value == 0) {
        out("0");
        return;
    }
    while (value > 0 && n < sizeof(digits)) {
        digits[n++] = (char)('0' + value % 10);
        value /= 10;
    }
    while (n > 0) {
        out_n(&digits[--n], 1);
    }
}

static void out_hex(uintptr_t value)
{
    static const char hex[] = "0123456789abcdef";
    char digits[2 * sizeof(uintptr_t)];
    size_t n = 0;
    size_t i;

    out("0x");
    if (value == 0) {
        out("0");
        return;
    }
    while (value > 0 && n < sizeof(digits)) {
        digits[n++] = hex[value & 0xfu];
        value >>= 4;
    }
    for (i = n; i > 0; --i) {
        out_n(&digits[i - 1], 1);
    }
}

static int read_proc(const char *path, char *buf, size_t capacity)
{
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    size_t used = 0;

    if (fd < 0) {
        return -1;
    }
    while (used + 1 < capacity) {
        ssize_t n = read(fd, buf + used, capacity - used - 1);
        if (n > 0) {
            used += (size_t)n;
        } else if (n == 0) {
            break;
        } else if (errno == EINTR) {
            continue;
        } else {
            close(fd);
            return -1;
        }
    }
    close(fd);
    buf[used] = '\0';
    return used > 0 ? 0 : -1;
}

static const char *line_starting(const char *buf, const char *key)
{
    const char *p = buf;
    size_t key_len = strlen(key);

    while (*p != '\0') {
        const char *end = strchr(p, '\n');
        if (strncmp(p, key, key_len) == 0) {
            return p;
        }
        if (end == NULL) {
            break;
        }
        p = end + 1;
    }
    return NULL;
}

static unsigned long long kb_value(const char *buf, const char *key)
{
    const char *line = line_starting(buf, key);
    const char *p;
    unsigned long long value = 0;
    int saw_digit = 0;

    if (line == NULL) {
        return ULLONG_MAX;
    }
    p = line + strlen(key);
    while (*p != '\0' && *p != '\n' && (*p < '0' || *p > '9')) {
        ++p;
    }
    while (*p >= '0' && *p <= '9') {
        saw_digit = 1;
        value = value * 10 + (unsigned long long)(*p - '0');
        ++p;
    }
    return saw_digit ? value : ULLONG_MAX;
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

static int parse_address(char **cursor, uintptr_t *value)
{
    char *p = *cursor;
    uintptr_t result = 0;
    int digits = 0;

    while (*p != '\0') {
        int d = hex_digit(*p);
        if (d < 0) {
            break;
        }
        result = (result << 4) | (uintptr_t)d;
        ++p;
        ++digits;
    }
    if (digits == 0) {
        return -1;
    }
    *cursor = p;
    *value = result;
    return 0;
}

static int space_char(char c)
{
    return c == ' ' || c == '\t';
}

static int region_kind(const char *line, const char *path)
{
    if (strstr(line, "[heap]") != NULL) {
        return KIND_HEAP;
    }
    if (strstr(line, "[stack]") != NULL) {
        return KIND_STACK;
    }
    if (path != NULL && *path != '\0') {
        return KIND_FILE;
    }
    return KIND_ANONYMOUS;
}

static const char *kind_name(int kind)
{
    switch (kind) {
    case KIND_HEAP:
        return "heap";
    case KIND_STACK:
        return "stack";
    case KIND_FILE:
        return "file";
    case KIND_ANONYMOUS:
        return "anonymous";
    default:
        return "none";
    }
}

static void match_target(uintptr_t address, int role, uintptr_t start,
                         uintptr_t end, const char *perms, int kind,
                         struct region regions[NREGIONS])
{
    struct region *r;

    if (address == 0 || address < start || address >= end) {
        return;
    }
    r = &regions[role];
    if (r->found) {
        return;
    }
    r->found = 1;
    r->start = start;
    r->end = end;
    memcpy(r->perms, perms, 4);
    r->perms[4] = '\0';
    r->kind = kind;
}

static void scan_maps(char *buf, const uintptr_t addresses[NREGIONS],
                      struct metrics *m)
{
    char *line = buf;

    memset(m->regions, 0, sizeof(m->regions));
    m->heap_kb = 0;
    m->stack_kb = 0;
    m->vma_count = 0;

    while (*line != '\0') {
        char *newline = strchr(line, '\n');
        char *p;
        char *perms;
        char *path;
        uintptr_t start;
        uintptr_t end;
        unsigned long long size_kb;
        int kind;
        int field;

        if (newline != NULL) {
            *newline = '\0';
        }

        p = line;
        if (parse_address(&p, &start) == 0 && *p == '-') {
            ++p;
            if (parse_address(&p, &end) == 0 && space_char(*p)) {
                while (space_char(*p)) {
                    ++p;
                }
                perms = p;
                path = perms;
                for (field = 0; field < 4; ++field) {
                    while (*path != '\0' && !space_char(*path)) {
                        ++path;
                    }
                    while (space_char(*path)) {
                        ++path;
                    }
                }
                kind = region_kind(line, path);
                size_kb = (unsigned long long)(end - start) / 1024u;
                ++m->vma_count;
                if (kind == KIND_HEAP) {
                    m->heap_kb += size_kb;
                } else if (kind == KIND_STACK) {
                    m->stack_kb += size_kb;
                }
                for (field = 0; field < NREGIONS; ++field) {
                    match_target(addresses[field], field, start, end,
                                 perms, kind, m->regions);
                }
            }
        }

        if (newline == NULL) {
            break;
        }
        line = newline + 1;
    }
}

static void record_check(const char *stage, const char *name, int condition)
{
    ++g_checks;
    if (!condition) {
        ++g_failures;
    }
    out("CHECK stage=");
    out(stage);
    out(" id=");
    out(name);
    out(" result=");
    out(condition ? "PASS" : "FAIL");
    out("\n");
}

static long long kb_delta(unsigned long long after, unsigned long long before)
{
    return (long long)after - (long long)before;
}

static void print_region(const char *stage, const char *role,
                         const struct region *r, uintptr_t address)
{
    out("REG stage=");
    out(stage);
    out(" role=");
    out(role);
    out(" addr=");
    out_hex(address);
    out(" found=");
    out_u64((unsigned long long)r->found);
    out(" kind=");
    out(kind_name(r->kind));
    if (r->found) {
        out(" range=");
        out_hex(r->start);
        out("-");
        out_hex(r->end);
        out(" perms=");
        out(r->perms);
    }
    out("\n");
}

int main(void);

static void take_snapshot(const char *stage, uintptr_t small_addr,
                          uintptr_t large_addr, uintptr_t stack_addr,
                          struct metrics *m)
{
    uintptr_t addresses[NREGIONS];

    addresses[0] = (uintptr_t)&main;
    addresses[1] = stack_addr;
    addresses[2] = small_addr;
    addresses[3] = large_addr;

    if (read_proc("/proc/self/maps", maps_buf, sizeof(maps_buf)) != 0 ||
        read_proc("/proc/self/status", status_buf, sizeof(status_buf)) != 0 ||
        read_proc("/proc/self/smaps_rollup", rollup_buf,
                  sizeof(rollup_buf)) != 0) {
        out("FATAL stage=");
        out(stage);
        out(" proc_read_failed\n");
        _exit(2);
    }

    out("\n=== MAPS stage=");
    out(stage);
    out(" ===\n");
    out(maps_buf);
    out("=== STATUS stage=");
    out(stage);
    out(" ===\n");
    out(status_buf);
    out("=== SMAPS_ROLLUP stage=");
    out(stage);
    out(" ===\n");
    out(rollup_buf);

    m->vmsize = kb_value(status_buf, "VmSize:");
    m->vmrss = kb_value(status_buf, "VmRSS:");
    m->rss_anon = kb_value(status_buf, "RssAnon:");
    m->vmdata = kb_value(status_buf, "VmData:");
    m->vmstk = kb_value(status_buf, "VmStk:");
    m->vmexe = kb_value(status_buf, "VmExe:");
    m->rollup_rss = kb_value(rollup_buf, "Rss:");
    m->pss = kb_value(rollup_buf, "Pss:");
    m->anonymous = kb_value(rollup_buf, "Anonymous:");
    m->private_dirty = kb_value(rollup_buf, "Private_Dirty:");
    scan_maps(maps_buf, addresses, m);

    out("MEM stage=");
    out(stage);
    out(" vmsize_kb=");
    out_u64(m->vmsize);
    out(" vmrss_kb=");
    out_u64(m->vmrss);
    out(" rss_anon_kb=");
    out_u64(m->rss_anon);
    out(" vmdata_kb=");
    out_u64(m->vmdata);
    out(" vmstk_kb=");
    out_u64(m->vmstk);
    out(" vmexe_kb=");
    out_u64(m->vmexe);
    out("\n");

    out("ROLL stage=");
    out(stage);
    out(" rss_kb=");
    out_u64(m->rollup_rss);
    out(" pss_kb=");
    out_u64(m->pss);
    out(" anonymous_kb=");
    out_u64(m->anonymous);
    out(" private_dirty_kb=");
    out_u64(m->private_dirty);
    out("\n");

    out("VMA stage=");
    out(stage);
    out(" count=");
    out_u64(m->vma_count);
    out(" heap_kb=");
    out_u64(m->heap_kb);
    out(" stack_kb=");
    out_u64(m->stack_kb);
    out("\n");

    print_region(stage, "text", &m->regions[0], addresses[0]);
    print_region(stage, "stack", &m->regions[1], addresses[1]);
    print_region(stage, "small", &m->regions[2], addresses[2]);
    print_region(stage, "large", &m->regions[3], addresses[3]);

    record_check(stage, "maps_and_vmas_present", m->vma_count > 0);
    record_check(stage, "status_vm_fields_present",
                 m->vmsize != ULLONG_MAX && m->vmrss != ULLONG_MAX &&
                 m->rss_anon != ULLONG_MAX);
    record_check(stage, "rollup_fields_present",
                 m->rollup_rss != ULLONG_MAX && m->pss != ULLONG_MAX &&
                 m->anonymous != ULLONG_MAX);
    record_check(stage, "text_address_mapped", m->regions[0].found);
    record_check(stage, "stack_address_in_stack_vma",
                 m->regions[1].found && m->regions[1].kind == KIND_STACK);
}

static void print_comparison_row(const char *stage, const struct metrics *m)
{
    out("CMP stage=");
    out(stage);
    out(" vms=");
    out_u64(m->vmsize);
    out(" rss=");
    out_u64(m->vmrss);
    out(" srss=");
    out_u64(m->rollup_rss);
    out(" pss=");
    out_u64(m->pss);
    out(" anon=");
    out_u64(m->anonymous);
    out(" heap=");
    out_u64(m->heap_kb);
    out("\n");
}

int main(void)
{
    struct metrics stages[6];
    int stack_anchor = 0;
    long page_size;
    unsigned char *small;
    unsigned char *large;
    uintptr_t small_addr;
    uintptr_t large_addr;
    size_t offset;
    int i;

    page_size = sysconf(_SC_PAGESIZE);
    if (page_size <= 0) {
        page_size = 4096;
    }

    out("CONFIG small_bytes=");
    out_u64(SMALL_BYTES);
    out(" large_bytes=");
    out_u64(LARGE_BYTES);
    out(" touch_step_bytes=");
    out_u64((unsigned long long)page_size);
    out(" pid=");
    out_u64((unsigned long long)getpid());
    out("\n");

    take_snapshot("before", 0, 0, (uintptr_t)&stack_anchor, &stages[0]);

    small = malloc(SMALL_BYTES);
    record_check("small", "malloc_returns", small != NULL);
    if (small == NULL) {
        out("FATAL stage=small malloc_failed\n");
        return 2;
    }
    small_addr = (uintptr_t)small;
    take_snapshot("small", small_addr, 0, (uintptr_t)&stack_anchor,
                  &stages[1]);
    record_check("small", "small_address_mapped",
                 stages[1].regions[2].found);
    record_check("small", "small_region_is_heap",
                 stages[1].regions[2].found &&
                 stages[1].regions[2].kind == KIND_HEAP &&
                 stages[1].heap_kb > 0);
    record_check("small", "small_vmsize_growth_positive",
                 kb_delta(stages[1].vmsize, stages[0].vmsize) > 0);

    large = malloc(LARGE_BYTES);
    record_check("large_untouched", "malloc_returns", large != NULL);
    if (large == NULL) {
        out("FATAL stage=large_untouched malloc_failed\n");
        return 2;
    }
    large_addr = (uintptr_t)large;
    take_snapshot("large_untouched", small_addr, large_addr,
                  (uintptr_t)&stack_anchor, &stages[2]);
    record_check("large_untouched", "large_address_mapped",
                 stages[2].regions[3].found);
    record_check("large_untouched", "large_region_anonymous",
                 stages[2].regions[3].kind == KIND_ANONYMOUS);
    record_check("large_untouched", "large_vma_covers_request",
                 stages[2].regions[3].found &&
                 stages[2].regions[3].end - stages[2].regions[3].start >=
                     LARGE_BYTES);
    record_check("large_untouched", "vmsize_growth_covers_request",
                 kb_delta(stages[2].vmsize, stages[1].vmsize) >=
                     (long long)(LARGE_BYTES / 1024));
    record_check("large_untouched", "vmsize_growth_below_1mib_overhead",
                 kb_delta(stages[2].vmsize, stages[1].vmsize) <=
                     (long long)(LARGE_BYTES / 1024 + 1024));
    record_check("large_untouched", "rss_not_fully_resident_before_touch",
                 kb_delta(stages[2].vmrss, stages[1].vmrss) < 2048);

    for (offset = 0, i = 0; offset < LARGE_BYTES;
         offset += (size_t)page_size, ++i) {
        large[offset] = (unsigned char)i;
        g_sink += large[offset];
    }
    take_snapshot("touched", small_addr, large_addr,
                  (uintptr_t)&stack_anchor, &stages[3]);
    record_check("touched", "rss_growth_exceeds_6mib",
                 kb_delta(stages[3].vmrss, stages[2].vmrss) > 6 * 1024);
    record_check("touched", "rollup_rss_growth_exceeds_6mib",
                 kb_delta(stages[3].rollup_rss, stages[2].rollup_rss) >
                     6 * 1024);
    record_check("touched", "anonymous_growth_exceeds_6mib",
                 kb_delta(stages[3].anonymous, stages[2].anonymous) >
                     6 * 1024);
    record_check("touched", "rss_anon_growth_exceeds_6mib",
                 kb_delta(stages[3].rss_anon, stages[2].rss_anon) >
                     6 * 1024);

    free(large);
    take_snapshot("large_freed", small_addr, large_addr,
                  (uintptr_t)&stack_anchor, &stages[4]);
    record_check("large_freed", "vmsize_drop_exceeds_6mib",
                 kb_delta(stages[3].vmsize, stages[4].vmsize) > 6 * 1024);
    record_check("large_freed", "large_address_no_longer_mapped",
                 !stages[4].regions[3].found);
    record_check("large_freed", "vmrss_drop_exceeds_6mib",
                 kb_delta(stages[3].vmrss, stages[4].vmrss) > 6 * 1024);

    free(small);
    take_snapshot("all_freed", small_addr, large_addr,
                  (uintptr_t)&stack_anchor, &stages[5]);
    record_check("all_freed", "small_free_vmsize_unchanged",
                 stages[5].vmsize == stages[4].vmsize);
    record_check("all_freed", "small_free_heap_unchanged",
                 stages[5].heap_kb == stages[4].heap_kb);

    out("\nCMP unit=kB vms=VmSize rss=VmRSS srss=rollupRss anon=rollupAnonymous\n");
    print_comparison_row("before", &stages[0]);
    print_comparison_row("small", &stages[1]);
    print_comparison_row("large_untouched", &stages[2]);
    print_comparison_row("touched", &stages[3]);
    print_comparison_row("large_freed", &stages[4]);
    print_comparison_row("all_freed", &stages[5]);

    out("SUMMARY checks=");
    out_u64((unsigned long long)g_checks);
    out(" failures=");
    out_u64((unsigned long long)g_failures);
    out(" sink=");
    out_u64(g_sink);
    out("\n");
    return g_failures == 0 ? 0 : 1;
}
