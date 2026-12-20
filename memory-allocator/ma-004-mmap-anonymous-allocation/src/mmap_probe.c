#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <fcntl.h>
#include <malloc.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define MAPS_CAP (512 * 1024)
#define STATUS_CAP (16 * 1024)

static int checks = 0;
static int failures = 0;
static char maps_buf[MAPS_CAP];
static char status_buf[STATUS_CAP];

struct obuf {
    char buf[1024];
    size_t len;
};

struct vma_info {
    int found;
    unsigned long long start;
    unsigned long long end;
    char perms[5];
    char path[160];
};

static void ob_ch(struct obuf *o, char c)
{
    if (o->len < sizeof(o->buf) - 1)
        o->buf[o->len++] = c;
}

static void ob_str(struct obuf *o, const char *s)
{
    while (*s)
        ob_ch(o, *s++);
}

static void ob_u64(struct obuf *o, unsigned long long v)
{
    char tmp[32];
    int n = 0;

    if (v == 0) {
        ob_ch(o, '0');
        return;
    }
    while (v) {
        tmp[n++] = (char)('0' + (int)(v % 10));
        v /= 10;
    }
    while (n > 0)
        ob_ch(o, tmp[--n]);
}

static void ob_hex(struct obuf *o, unsigned long long v)
{
    static const char digits[] = "0123456789abcdef";
    char tmp[32];
    int n = 0;

    ob_str(o, "0x");
    if (v == 0) {
        ob_ch(o, '0');
        return;
    }
    while (v) {
        tmp[n++] = digits[v & 15ULL];
        v >>= 4;
    }
    while (n > 0)
        ob_ch(o, tmp[--n]);
}

static void ob_key_u64(struct obuf *o, const char *key, unsigned long long v)
{
    ob_ch(o, ' ');
    ob_str(o, key);
    ob_ch(o, '=');
    ob_u64(o, v);
}

static void ob_key_hex(struct obuf *o, const char *key, unsigned long long v)
{
    ob_ch(o, ' ');
    ob_str(o, key);
    ob_ch(o, '=');
    ob_hex(o, v);
}

static void ob_key_str(struct obuf *o, const char *key, const char *v)
{
    ob_ch(o, ' ');
    ob_str(o, key);
    ob_ch(o, '=');
    ob_str(o, v);
}

static void ob_flush(struct obuf *o)
{
    size_t off = 0;

    while (off < o->len) {
        ssize_t w = write(STDOUT_FILENO, o->buf + off, o->len - off);
        if (w <= 0)
            break;
        off += (size_t)w;
    }
    o->len = 0;
}

static void check(const char *name, int cond)
{
    struct obuf o = { { 0 }, 0 };

    checks++;
    if (!cond)
        failures++;
    ob_str(&o, "CHECK name=");
    ob_str(&o, name);
    ob_str(&o, " result=");
    ob_str(&o, cond ? "PASS" : "FAIL");
    ob_ch(&o, '\n');
    ob_flush(&o);
}

static size_t read_proc(const char *path, char *buf, size_t cap)
{
    int fd = open(path, O_RDONLY);
    size_t used = 0;
    ssize_t r;

    if (fd < 0)
        return 0;
    while (used < cap - 1) {
        r = read(fd, buf + used, cap - 1 - used);
        if (r <= 0)
            break;
        used += (size_t)r;
    }
    close(fd);
    buf[used] = '\0';
    return used;
}

static const char *skip_field(const char *p)
{
    while (*p == ' ')
        p++;
    while (*p && *p != ' ')
        p++;
    return p;
}

static int find_vma(uintptr_t addr, struct vma_info *v)
{
    size_t n;
    char *line;

    memset(v, 0, sizeof(*v));
    n = read_proc("/proc/self/maps", maps_buf, sizeof(maps_buf));
    if (n == 0)
        return 0;
    line = maps_buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        char *endp = NULL;
        unsigned long long start;
        unsigned long long end;

        if (nl)
            *nl = '\0';
        start = strtoull(line, &endp, 16);
        if (endp != line && *endp == '-') {
            end = strtoull(endp + 1, &endp, 16);
            if (endp && *endp == ' ') {
                const char *q = endp + 1;
                size_t perms_len;
                const char *path;

                while (*q == ' ')
                    q++;
                perms_len = strcspn(q, " ");
                if (perms_len == 4 && start <= (unsigned long long)addr &&
                    (unsigned long long)addr < end) {
                    v->found = 1;
                    v->start = start;
                    v->end = end;
                    memcpy(v->perms, q, 4);
                    v->perms[4] = '\0';
                    q += 4;
                    q = skip_field(q); /* offset */
                    q = skip_field(q); /* dev */
                    q = skip_field(q); /* inode */
                    while (*q == ' ')
                        q++;
                    path = q;
                    strncpy(v->path, path, sizeof(v->path) - 1);
                    v->path[sizeof(v->path) - 1] = '\0';
                    return 1;
                }
            }
        }
        if (!nl)
            break;
        line = nl + 1;
    }
    return 0;
}

static const char *region_of(const struct vma_info *v)
{
    if (!v->found)
        return "none";
    if (strcmp(v->path, "[heap]") == 0)
        return "heap";
    if (strcmp(v->path, "[stack]") == 0)
        return "stack";
    if (v->path[0] == '\0') {
        if (v->perms[0] == 'r' && v->perms[1] == 'w')
            return "anon";
        return "special";
    }
    return "file";
}

static unsigned long vm_size_kb(void)
{
    size_t n = read_proc("/proc/self/status", status_buf, sizeof(status_buf));
    char *line;

    if (n == 0)
        return 0;
    line = status_buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        if (nl)
            *nl = '\0';
        if (strncmp(line, "VmSize:", 7) == 0)
            return strtoul(line + 7, NULL, 10);
        if (!nl)
            break;
        line = nl + 1;
    }
    return 0;
}

static unsigned long heap_vma_kb(void)
{
    size_t n = read_proc("/proc/self/maps", maps_buf, sizeof(maps_buf));
    char *line;

    if (n == 0)
        return 0;
    line = maps_buf;
    while (line && *line) {
        char *nl = strchr(line, '\n');
        char *endp = NULL;
        unsigned long long start;

        if (nl)
            *nl = '\0';
        start = strtoull(line, &endp, 16);
        if (endp != line && *endp == '-') {
            unsigned long long end = strtoull(endp + 1, &endp, 16);
            if (endp && strstr(endp, "[heap]") && end > start)
                return (unsigned long)((end - start) / 1024ULL);
        }
        if (!nl)
            break;
        line = nl + 1;
    }
    return 0;
}

static void baseline(const char *scenario, const char *stage)
{
    struct obuf o = { { 0 }, 0 };

    ob_str(&o, "BASELINE scenario=");
    ob_str(&o, scenario);
    ob_key_str(&o, "stage", stage);
    ob_key_u64(&o, "vmsize_kb", vm_size_kb());
    ob_key_u64(&o, "heap_kb", heap_vma_kb());
    ob_ch(&o, '\n');
    ob_flush(&o);
}

static void report_alloc(const char *scenario, const char *stage, size_t req, void *p)
{
    struct vma_info v;
    const char *region;
    struct obuf o = { { 0 }, 0 };

    find_vma((uintptr_t)p, &v);
    region = region_of(&v);
    ob_str(&o, "ALLOC scenario=");
    ob_str(&o, scenario);
    ob_key_str(&o, "stage", stage);
    ob_key_u64(&o, "req", req);
    ob_key_hex(&o, "ptr", (unsigned long long)(uintptr_t)p);
    ob_key_u64(&o, "usable", malloc_usable_size(p));
    ob_key_str(&o, "region", region);
    ob_key_hex(&o, "vma_start", v.start);
    ob_key_hex(&o, "vma_end", v.end);
    ob_key_u64(&o, "vma_kb", v.found ? (v.end - v.start) / 1024ULL : 0ULL);
    ob_key_hex(&o, "offset", v.found ? (unsigned long long)((uintptr_t)p - (uintptr_t)v.start) : 0ULL);
    ob_key_u64(&o, "heap_kb", heap_vma_kb());
    ob_key_u64(&o, "vmsize_kb", vm_size_kb());
    ob_ch(&o, '\n');
    ob_flush(&o);
}

static void report_after_free(const char *scenario, const char *stage, size_t req, uintptr_t addr)
{
    struct vma_info v;
    const char *region;
    struct obuf o = { { 0 }, 0 };

    find_vma(addr, &v);
    region = region_of(&v);
    ob_str(&o, "AFTER_FREE scenario=");
    ob_str(&o, scenario);
    ob_key_str(&o, "stage", stage);
    ob_key_u64(&o, "req", req);
    ob_key_hex(&o, "ptr", (unsigned long long)addr);
    ob_key_u64(&o, "still_mapped", (unsigned long long)v.found);
    ob_key_str(&o, "region_after", region);
    ob_key_u64(&o, "heap_kb", heap_vma_kb());
    ob_key_u64(&o, "vmsize_kb", vm_size_kb());
    ob_ch(&o, '\n');
    ob_flush(&o);
}

static void do_one(size_t req)
{
    unsigned long vs_before;
    unsigned long heap_before;
    void *p;
    struct vma_info v;
    const char *region;
    uintptr_t addr;
    int still;
    unsigned long vs_after;

    baseline("one", "before_alloc");
    vs_before = vm_size_kb();
    heap_before = heap_vma_kb();
    p = malloc(req);
    check("one_alloc_nonnull", p != NULL);
    if (!p)
        return;
    report_alloc("one", "alloc", req, p);
    find_vma((uintptr_t)p, &v);
    region = region_of(&v);
    check("one_region_heap_or_anon", strcmp(region, "heap") == 0 || strcmp(region, "anon") == 0);
    if (strcmp(region, "anon") == 0) {
        check("one_anon_offset_16", (uintptr_t)p - (uintptr_t)v.start == 0x10);
        check("one_anon_vmsize_grew", vm_size_kb() > vs_before);
        check("one_anon_heap_unchanged", heap_vma_kb() == heap_before);
    }
    addr = (uintptr_t)p;
    free(p);
    report_after_free("one", "freed", req, addr);
    find_vma(addr, &v);
    still = v.found;
    vs_after = vm_size_kb();
    if (strcmp(region, "anon") == 0) {
        check("one_anon_unmapped_on_free", still == 0);
        check("one_anon_vmsize_returned", vs_after <= vs_before);
    } else {
        check("one_heap_still_mapped", still == 1);
    }
}

static void do_cold(size_t req)
{
    void *p;
    struct vma_info v;
    uintptr_t addr;

    baseline("cold", "before_alloc");
    p = malloc(req);
    check("cold_alloc_nonnull", p != NULL);
    if (!p)
        return;
    report_alloc("cold", "alloc", req, p);
    find_vma((uintptr_t)p, &v);
    check("cold_is_anon", strcmp(region_of(&v), "anon") == 0);
    check("cold_anon_offset_16", (uintptr_t)p - (uintptr_t)v.start == 0x10);
    addr = (uintptr_t)p;
    free(p);
    report_after_free("cold", "freed", req, addr);
    check("cold_unmapped_on_free", find_vma(addr, &v) == 0);
}

static void do_dynamic(size_t req, size_t larger)
{
    void *p1;
    void *p2;
    void *p3;
    void *p4;
    struct vma_info v1;
    struct vma_info v2;
    struct vma_info v3;
    struct vma_info v4;
    uintptr_t a1;
    uintptr_t a3;

    baseline("dynamic", "before_alloc");
    p1 = malloc(req);
    check("dynamic_stage1_nonnull", p1 != NULL);
    if (!p1)
        return;
    report_alloc("dynamic", "1_first_alloc", req, p1);
    find_vma((uintptr_t)p1, &v1);
    check("dynamic_stage1_is_anon", strcmp(region_of(&v1), "anon") == 0);
    a1 = (uintptr_t)p1;
    free(p1);
    report_after_free("dynamic", "1_after_free", req, a1);
    check("dynamic_stage1_unmapped", find_vma(a1, &v1) == 0);

    p2 = malloc(req);
    check("dynamic_stage2_nonnull", p2 != NULL);
    if (!p2)
        return;
    report_alloc("dynamic", "2_same_size_again", req, p2);
    find_vma((uintptr_t)p2, &v2);
    check("dynamic_stage2_is_heap", strcmp(region_of(&v2), "heap") == 0);

    p3 = malloc(larger);
    check("dynamic_stage3_nonnull", p3 != NULL);
    if (!p3) {
        free(p2);
        return;
    }
    report_alloc("dynamic", "3_larger_alloc", larger, p3);
    find_vma((uintptr_t)p3, &v3);
    check("dynamic_stage3_is_anon", strcmp(region_of(&v3), "anon") == 0);
    a3 = (uintptr_t)p3;
    free(p3);
    report_after_free("dynamic", "3_after_free", larger, a3);
    check("dynamic_stage3_unmapped", find_vma(a3, &v3) == 0);

    p4 = malloc(larger);
    check("dynamic_stage4_nonnull", p4 != NULL);
    if (!p4) {
        free(p2);
        return;
    }
    report_alloc("dynamic", "4_larger_again", larger, p4);
    find_vma((uintptr_t)p4, &v4);
    check("dynamic_stage4_is_heap", strcmp(region_of(&v4), "heap") == 0);

    free(p4);
    free(p2);
}

static void do_pinned(int threshold, size_t req)
{
    void *p1;
    void *p2;
    struct vma_info v1;
    struct vma_info v2;
    const char *r1;
    const char *r2;
    uintptr_t a1;

    baseline("pinned", "before_mallopt");
    check("pinned_mallopt_ok", mallopt(M_MMAP_THRESHOLD, threshold) == 1);
    p1 = malloc(req);
    check("pinned_pass1_nonnull", p1 != NULL);
    if (!p1)
        return;
    find_vma((uintptr_t)p1, &v1);
    r1 = region_of(&v1);
    report_alloc("pinned", "1_first_alloc", req, p1);
    a1 = (uintptr_t)p1;
    free(p1);
    report_after_free("pinned", "1_after_free", req, a1);

    p2 = malloc(req);
    check("pinned_pass2_nonnull", p2 != NULL);
    if (!p2)
        return;
    find_vma((uintptr_t)p2, &v2);
    r2 = region_of(&v2);
    report_alloc("pinned", "2_same_size_again", req, p2);
    check("pinned_region_stable", strcmp(r1, r2) == 0);
    if (strcmp(r1, "anon") == 0)
        check("pinned_anon_stays_anon", strcmp(r2, "anon") == 0);
    else
        check("pinned_heap_stays_heap", strcmp(r2, "heap") == 0);
    free(p2);
}

static void warm_allocator(void)
{
    void *p = malloc(16);
    if (p)
        free(p);
}

int main(int argc, char **argv)
{
    if (argc >= 3 && strcmp(argv[1], "one") == 0) {
        warm_allocator();
    } else if (argc >= 4 && strcmp(argv[1], "dynamic") == 0) {
        warm_allocator();
    } else if (argc >= 4 && strcmp(argv[1], "pinned") == 0) {
        warm_allocator();
    }
    if (argc == 3 && strcmp(argv[1], "one") == 0) {
        size_t req = strtoull(argv[2], NULL, 10);
        do_one(req);
    } else if (argc == 4 && strcmp(argv[1], "dynamic") == 0) {
        size_t req = strtoull(argv[2], NULL, 10);
        size_t larger = strtoull(argv[3], NULL, 10);
        do_dynamic(req, larger);
    } else if (argc == 4 && strcmp(argv[1], "pinned") == 0) {
        int threshold = (int)strtoul(argv[2], NULL, 10);
        size_t req = strtoull(argv[3], NULL, 10);
        do_pinned(threshold, req);
    } else if (argc == 3 && strcmp(argv[1], "cold") == 0) {
        size_t req = strtoull(argv[2], NULL, 10);
        do_cold(req);
    } else {
        struct obuf o = { { 0 }, 0 };
        ob_str(&o, "usage: mmap_probe cold <bytes> | one <bytes> | dynamic <bytes> <larger-bytes> | pinned <threshold-bytes> <bytes>\n");
        ob_flush(&o);
        return 2;
    }
    {
        struct obuf o = { { 0 }, 0 };
        ob_str(&o, "SUMMARY checks=");
        ob_u64(&o, (unsigned long long)checks);
        ob_str(&o, " failures=");
        ob_u64(&o, (unsigned long long)failures);
        ob_ch(&o, '\n');
        ob_flush(&o);
    }
    return failures ? 1 : 0;
}
