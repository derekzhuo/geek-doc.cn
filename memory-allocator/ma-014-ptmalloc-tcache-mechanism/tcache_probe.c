#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <fcntl.h>
#include <malloc.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* glibc 2.39 x86_64 常量：MINSIZE=32，MALLOC_ALIGNMENT=16，SIZE_SZ=8。 */
#define TCACHE_BINS 64
#define MINSIZE 32ULL
#define MALLOC_ALIGNMENT 16ULL
/* tcache_perthread_struct：uint16_t counts[64] 在前，指针 entries[64] 在后。 */
#define TCACHE_HDR_BYTES (TCACHE_BINS * 2)
#define TCACHE_STRUCT_BYTES (TCACHE_BINS * 2 + TCACHE_BINS * 8)

static uintptr_t g_tcache_base;
static int g_tcache_known;

/* 阻止编译器把“已释放地址的整数形式”继续当原指针做生命周期分析。 */
static __attribute__((noinline)) uintptr_t opaque_ptr(uintptr_t x)
{
    __asm__ volatile("" : "+r"(x));
    return x;
}

/* 诊断读取：用整数地址访问已释放 chunk 的用户区，避免把旧指针再当活指针用。 */
static uint64_t rd64(uintptr_t a)
{
    uint64_t v;
    memcpy(&v, (const void *)a, sizeof(v));
    return v;
}

static void wr64(uintptr_t a, uint64_t v)
{
    memcpy((void *)a, &v, sizeof(v));
}

static size_t chunk_size_for(size_t req)
{
    size_t nb = (req + 8 + MALLOC_ALIGNMENT - 1) & ~(MALLOC_ALIGNMENT - 1);
    return nb < MINSIZE ? MINSIZE : nb;
}

static size_t tcache_idx_for(size_t req)
{
    size_t nb = chunk_size_for(req);
    return (nb - MINSIZE + MALLOC_ALIGNMENT - 1) / MALLOC_ALIGNMENT;
}

static void head(const char *tag, uintptr_t user)
{
    uint64_t prev = rd64(user - 16);
    uint64_t raw = rd64(user - 8);
    printf("HEAD %-18s p=%p prev=0x%llx size=0x%llx cs=%llu P=%d\n", tag,
           (void *)user, (unsigned long long)prev, (unsigned long long)raw,
           (unsigned long long)(raw & ~7ULL), (int)(raw & 1ULL));
}

static void mi(const char *tag)
{
    struct mallinfo2 m = mallinfo2();
    printf("MI   %-18s arena=%zu uordblks=%zu fordblks=%zu ordblks=%zu "
           "smblks=%zu fsmblks=%zu\n",
           tag, m.arena, m.uordblks, m.fordblks, m.ordblks,
           m.smblks, m.fsmblks);
}

/* 从 /proc/self/maps 找到 [heap] 区间，用于在堆里定位 tcache_perthread_struct。
   用原始 read 读取，避免 stdio 内部分配干扰后面的 mallinfo2 对比。 */
static int heap_range(uintptr_t *lo, uintptr_t *hi)
{
    static char maps[16384];
    int fd = open("/proc/self/maps", O_RDONLY);
    if (fd < 0)
        return 0;
    size_t total = 0;
    ssize_t n;
    while (total < sizeof(maps) - 1
           && (n = read(fd, maps + total, sizeof(maps) - 1 - total)) > 0)
        total += (size_t)n;
    close(fd);
    if (total == 0)
        return 0;
    maps[total] = '\0';

    char *p = maps;
    while (p && *p) {
        char *nl = strchr(p, '\n');
        if (nl)
            *nl = '\0';
        if (strstr(p, "[heap]")) {
            unsigned long a = 0, b = 0;
            if (sscanf(p, "%lx-%lx", &a, &b) == 2) {
                *lo = (uintptr_t)a;
                *hi = (uintptr_t)b;
                return 1;
            }
        }
        if (!nl)
            break;
        p = nl + 1;
    }
    return 0;
}

/*
 * tcache 结构挂在 libc 的线程局部存储里，没有公开符号。探针改用已知的
 * entries[idx] 头指针在 [heap] 里回查：命中指针所在槽位减去结构体偏移，
 * 再核对同一下标的 counts[idx] 与全表计数是否合理，从而读出每线程缓存。
 */
static int tcache_locate(uintptr_t head_ptr, size_t idx, unsigned expect)
{
    uintptr_t lo = 0, hi = 0;
    if (!heap_range(&lo, &hi))
        return 0;
    int hits = 0;
    for (uintptr_t a = lo; a + 8 <= hi; a += 8) {
        uintptr_t v;
        memcpy(&v, (const void *)a, sizeof(v));
        if (v != head_ptr)
            continue;
        uintptr_t base = a - (TCACHE_HDR_BYTES + idx * 8);
        if (base < lo || base + TCACHE_STRUCT_BYTES > hi)
            continue;
        uint16_t c;
        memcpy(&c, (const void *)(base + idx * 2), sizeof(c));
        if (c != expect)
            continue;
        int plausible = 1;
        for (size_t i = 0; i < TCACHE_BINS; ++i) {
            uint16_t ci;
            memcpy(&ci, (const void *)(base + i * 2), sizeof(ci));
            if (ci > 16) {
                plausible = 0;
                break;
            }
        }
        if (!plausible)
            continue;
        g_tcache_base = base;
        g_tcache_known = 1;
        hits++;
        break;
    }
    return hits;
}

static unsigned tcache_count_at(size_t idx)
{
    uint16_t c = 0;
    if (g_tcache_known)
        memcpy(&c, (const void *)(g_tcache_base + idx * 2), sizeof(c));
    return c;
}

static uintptr_t tcache_entry_at(size_t idx)
{
    uintptr_t e = 0;
    if (g_tcache_known)
        memcpy(&e, (const void *)(g_tcache_base + TCACHE_HDR_BYTES + idx * 8),
               sizeof(e));
    return e;
}

static void tcache_print(const char *tag, size_t idx, uintptr_t head_ptr,
                         unsigned expect)
{
    if (!g_tcache_known && head_ptr != 0) {
        int hits = tcache_locate(head_ptr, idx, expect);
        if (!hits) {
            printf("TCACHE %-18s idx=%zu locate_failed=1\n", tag, idx);
            return;
        }
    }
    if (!g_tcache_known) {
        printf("TCACHE %-18s idx=%zu unknown=1\n", tag, idx);
        return;
    }
    int used = 0;
    for (size_t i = 0; i < TCACHE_BINS; ++i) {
        uint16_t ci;
        memcpy(&ci, (const void *)(g_tcache_base + i * 2), sizeof(ci));
        if (ci)
            used++;
    }
    printf("TCACHE %-18s idx=%zu count=%u entries[%zu]=%p used_bins=%d base=%p\n",
           tag, idx, tcache_count_at(idx), idx,
           (void *)tcache_entry_at(idx), used, (void *)g_tcache_base);
}

static void entry_print(const char *tag, uintptr_t user, uintptr_t old_head)
{
    uintptr_t enc = (uintptr_t)rd64(user);
    uintptr_t key = (uintptr_t)rd64(user + 8);
    uintptr_t exp = (user >> 12) ^ old_head;
    printf("ENTRY %-18s p=%p next_enc=0x%llx expect=0x%llx protect_match=%d "
           "key=0x%llx key_nz=%d\n",
           tag, (void *)user, (unsigned long long)enc, (unsigned long long)exp,
           (int)(enc == exp), (unsigned long long)key, (int)(key != 0));
}

static void case_lifo(void)
{
    printf("CASE lifo_reuse\n");
    size_t idx = tcache_idx_for(64);
    void *p[3];
    uintptr_t pa[3];
    for (int i = 0; i < 3; ++i) {
        p[i] = malloc(64);
        pa[i] = (uintptr_t)p[i];
    }
    printf("ADDR alloc a=%p b=%p c=%p idx=%zu\n", p[0], p[1], p[2], idx);
    mi("before_free");

    free(p[0]);
    tcache_print("free_a", idx, pa[0], 1);
    entry_print("free_a", pa[0], 0);
    free(p[1]);
    tcache_print("free_b", idx, pa[1], 2);
    entry_print("free_b", pa[1], pa[0]);
    free(p[2]);
    tcache_print("free_c", idx, pa[2], 3);
    entry_print("free_c", pa[2], pa[1]);
    mi("after_free_3");

    uint64_t k0 = rd64(pa[0] + 8);
    uint64_t k1 = rd64(pa[1] + 8);
    uint64_t k2 = rd64(pa[2] + 8);
    printf("CHK keys_equal=%d,%d key_nonzero=%d\n",
           k0 == k1, k1 == k2, k0 != 0);

    void *r[3];
    uintptr_t ra[3];
    for (int i = 0; i < 3; ++i) {
        r[i] = malloc(64);
        ra[i] = (uintptr_t)r[i];
        printf("ADDR get_%d p=%p\n", i, r[i]);
    }
    printf("CHK lifo_order=%d,%d,%d\n",
           ra[0] == pa[2], ra[1] == pa[1], ra[2] == pa[0]);
    uint64_t k_after = rd64(ra[0] + 8);
    printf("CHK key_cleared_after_get=%d key=0x%llx\n",
           k_after == 0, (unsigned long long)k_after);
    tcache_print("take_3", idx, 0, 0);

    void *h = r[0];
    for (int round = 1; round <= 4; ++round) {
        size_t before = tcache_count_at(idx);
        uintptr_t h_addr = (uintptr_t)h;
        free(h);
        tcache_print("round_free", idx, 0, 0);
        size_t after_free = tcache_count_at(idx);
        void *q = malloc(64);
        printf("ROUND %d count_before=%zu count_freed=%zu same_ptr=%d q=%p\n",
               round, before, after_free, (uintptr_t)q == h_addr, q);
        tcache_print("round_alloc", idx, 0, 0);
        h = q;
    }
    mi("after_rounds");
    free(r[1]);
    free(r[2]);
    free(h);
}

static void case_fastbin(void)
{
    printf("CASE tcache_full_fastbin\n");
    size_t idx = tcache_idx_for(64);
    void *f[9];
    uintptr_t fa[9];
    for (int i = 0; i < 9; ++i) {
        f[i] = malloc(64);
        fa[i] = (uintptr_t)f[i];
    }
    printf("ADDR f0=%p f6=%p f7=%p f8=%p idx=%zu\n",
           f[0], f[6], f[7], f[8], idx);
    mi("before_free");

    for (int i = 0; i < 7; ++i)
        free(f[i]);
    mi("tcache_7");
    tcache_print("tcache_7", idx, fa[6], 7);

    free(f[7]);
    mi("fastbin_1");
    free(f[8]);
    mi("fastbin_2");
    tcache_print("after_spill_2", idx, 0, 0);
    printf("CHK tcache_head_f6=%d count=%u\n",
           tcache_entry_at(idx) == fa[6], tcache_count_at(idx));

    void *d[7];
    for (int i = 0; i < 7; ++i)
        d[i] = malloc(64);
    int drained = 1;
    for (int i = 0; i < 7; ++i)
        if ((uintptr_t)d[i] != fa[6 - i])
            drained = 0;
    printf("CHK drain_order_reversed=%d\n", drained);
    mi("tcache_drained");
    tcache_print("tcache_drained", idx, 0, 0);

    void *g0 = malloc(64);
    printf("CHK fastbin_head_f8=%d g0=%p\n", (uintptr_t)g0 == fa[8], g0);
    tcache_print("after_fastbin_get", idx, 0, 0);
    mi("after_stash_one");

    void *g1 = malloc(64);
    printf("CHK stash_returns_f7=%d g1=%p\n", (uintptr_t)g1 == fa[7], g1);
    tcache_print("after_stash_get", idx, 0, 0);
    mi("after_stash_get");
}

static void case_unsorted(void)
{
    printf("CASE tcache_full_unsorted\n");
    size_t idx = tcache_idx_for(160);
    void *sentinel = malloc(32);
    void *g[9];
    uintptr_t ga[9];
    for (int i = 0; i < 9; ++i) {
        g[i] = malloc(160);
        ga[i] = (uintptr_t)g[i];
    }
    printf("ADDR sentinel=%p g0=%p g6=%p g7=%p g8=%p idx=%zu\n",
           sentinel, g[0], g[6], g[7], g[8], idx);
    mi("before_free");
    head("g8_before", ga[8]);

    for (int i = 0; i < 7; ++i)
        free(g[i]);
    mi("tcache_7");
    tcache_print("tcache_7", idx, ga[6], 7);
    head("g8_after_7", ga[8]);

    free(g[7]);
    mi("unsorted_1");
    tcache_print("after_spill_1", idx, 0, 0);
    head("g8_after_spill", ga[8]);
    uint64_t prev = rd64(ga[8] - 16);
    uint64_t raw = rd64(ga[8] - 8);
    printf("CHK unsorted_prev=%llu expect=176 match=%d P_cleared=%d\n",
           (unsigned long long)prev, (int)(prev == 176),
           (int)((raw & 1ULL) == 0));

    void *d[7];
    for (int i = 0; i < 7; ++i)
        d[i] = malloc(160);
    int drained = 1;
    for (int i = 0; i < 7; ++i)
        if ((uintptr_t)d[i] != ga[6 - i])
            drained = 0;
    printf("CHK drain_order_reversed=%d\n", drained);
    tcache_print("tcache_drained", idx, 0, 0);
    mi("tcache_drained");

    void *r = malloc(160);
    printf("CHK unsorted_reuse=%d r=%p target=%p\n", (uintptr_t)r == ga[7], r,
           (void *)ga[7]);
    head("g8_after_reuse", ga[8]);
    tcache_print("after_reuse", idx, 0, 0);
    mi("after_reuse");
    (void)sentinel;
}

static void case_key(void)
{
    printf("CASE key_check_boundary\n");
    size_t idx = tcache_idx_for(64);
    void *p = malloc(64);
    uintptr_t pa = (uintptr_t)p;
    free(p);
    pa = opaque_ptr(pa);
    tcache_print("after_free", idx, pa, 1);
    uint64_t tkey = rd64(pa + 8);
    printf("KEY  after_free p=%p key=0x%llx nonzero=%d\n", (void *)pa,
           (unsigned long long)tkey, tkey != 0);
    printf("KEY  next_enc=0x%llx expect=0x%llx\n",
           (unsigned long long)rd64(pa),
           (unsigned long long)((pa >> 12) ^ 0));

    void *q = malloc(64);
    uintptr_t qa = (uintptr_t)q;
    uint64_t after = rd64(qa + 8);
    printf("CHK key_cleared_on_get=%d same_ptr=%d key_now=0x%llx\n",
           after == 0, qa == pa, (unsigned long long)after);

    /* 把刚学到的 tcache_key 写回用户区，再 free：key 命中但不在桶链表中。 */
    wr64(qa + 8, tkey);
    printf("SET  planted key=0x%llx at q+8\n", (unsigned long long)tkey);
    free(q);
    tcache_print("after_forged_free", idx, 0, 0);
    printf("CHK forged_key_free_accepted=%d count=%u\n",
           tcache_entry_at(idx) == qa, tcache_count_at(idx));
}

static void case_df_tcache(void)
{
    printf("CASE double_free_tcache\n");
    void *p = malloc(64);
    uintptr_t pa = (uintptr_t)p;
    printf("FREE first p=%p\n", p);
    free(p);
    pa = opaque_ptr(pa);
    printf("FREE second p=%p (expect abort)\n", (void *)pa);
    free((void *)pa);
    printf("UNEXPECTED second free returned\n");
}

static void case_df_fastbin(void)
{
    printf("CASE double_free_fastbin\n");
    size_t idx = tcache_idx_for(64);
    void *f[8];
    uintptr_t fa[8];
    for (int i = 0; i < 8; ++i) {
        f[i] = malloc(64);
        fa[i] = (uintptr_t)f[i];
    }
    for (int i = 0; i < 7; ++i)
        free(f[i]);
    tcache_print("tcache_full", idx, fa[6], 7);
    printf("FREE spill p=%p (goes to fastbin)\n", f[7]);
    free(f[7]);
    printf("FREE again p=%p (expect abort)\n", (void *)fa[7]);
    free((void *)fa[7]);
    printf("UNEXPECTED second free returned\n");
}

int main(int argc, char **argv)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    setvbuf(stderr, NULL, _IONBF, 0);
    if (argc < 2) {
        printf("usage: tcache_probe <lifo|fastbin|unsorted|key|df_tcache|df_fastbin>\n");
        return 2;
    }
    if (!strcmp(argv[1], "lifo"))
        case_lifo();
    else if (!strcmp(argv[1], "fastbin"))
        case_fastbin();
    else if (!strcmp(argv[1], "unsorted"))
        case_unsorted();
    else if (!strcmp(argv[1], "key"))
        case_key();
    else if (!strcmp(argv[1], "df_tcache"))
        case_df_tcache();
    else if (!strcmp(argv[1], "df_fastbin"))
        case_df_fastbin();
    else {
        printf("unknown case: %s\n", argv[1]);
        return 2;
    }
    return 0;
}
