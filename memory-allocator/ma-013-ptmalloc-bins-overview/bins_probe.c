#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <malloc.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* glibc x86_64: malloc_chunk 前两个成员各占 8 B，size 位于用户指针前 8 B。 */
static uint64_t prev_field(const void *user)
{
    uint64_t v;
    memcpy(&v, (const char *)user - 16, sizeof(v));
    return v;
}

static uint64_t size_field(const void *user)
{
    uint64_t v;
    memcpy(&v, (const char *)user - 8, sizeof(v));
    return v;
}

static void head(const char *tag, const void *user)
{
    uint64_t raw = size_field(user);
    uint64_t prev = prev_field(user);
    uint64_t cs = raw & ~7ULL;
    printf("HEAD %-20s p=%p prev=0x%llx size=0x%llx cs=%llu P=%d M=%d A=%d\n",
           tag, user, (unsigned long long)prev, (unsigned long long)raw,
           (unsigned long long)cs,
           (int)(raw & 1ULL), (int)((raw >> 1) & 1ULL), (int)((raw >> 2) & 1ULL));
}

static void mi(const char *tag)
{
    struct mallinfo2 m = mallinfo2();
    printf("MI   %-20s arena=%zu uordblks=%zu fordblks=%zu ordblks=%zu "
           "smblks=%zu fsmblks=%zu hblks=%zu hblkhd=%zu keepcost=%zu\n",
           tag, m.arena, m.uordblks, m.fordblks, m.ordblks,
           m.smblks, m.fsmblks, m.hblks, m.hblkhd, m.keepcost);
}

int main(void)
{
    /* 关掉 stdout 缓冲，避免 stdio 首次输出隐式插入一次 4096 B 分配。 */
    setvbuf(stdout, NULL, _IONBF, 0);

    printf("CASE tcache_lifo\n");
    void *t[3];
    for (int i = 0; i < 3; ++i)
        t[i] = malloc(64);
    mi("before_free");
    free(t[0]);
    free(t[1]);
    free(t[2]);
    mi("after_free_tcache");
    void *r[3];
    for (int i = 0; i < 3; ++i)
        r[i] = malloc(64);
    printf("CHK tcache_lifo order=c,b,a match=%d,%d,%d\n",
           r[0] == t[2], r[1] == t[1], r[2] == t[0]);
    free(r[0]);
    free(r[1]);
    free(r[2]);

    printf("CASE fastbin_spill\n");
    void *f[12];
    for (int i = 0; i < 12; ++i)
        f[i] = malloc(64);
    mi("before_spill");
    for (int i = 0; i < 7; ++i)
        free(f[i]);
    mi("tcache_full_7");
    for (int i = 7; i < 12; ++i)
        free(f[i]);
    mi("fastbin_spill_5");
    void *d[7];
    for (int i = 0; i < 7; ++i)
        d[i] = malloc(64);
    int drain_ok = 1;
    for (int i = 0; i < 7; ++i)
        if (d[i] != f[6 - i])
            drain_ok = 0;
    printf("CHK tcache_drain_lifo reversed_match=%d\n", drain_ok);
    mi("tcache_drained");
    void *g0 = malloc(64);
    void *g1 = malloc(64);
    printf("CHK fastbin_lifo top=f11,stash_top=f7 match=%d,%d\n",
           g0 == f[11], g1 == f[7]);
    mi("after_fastbin_refill");
    free(g0);
    free(g1);

    printf("CASE unsorted_split\n");
    mi("before_large_alloc");
    void *sentinel = malloc(32);
    void *big1 = malloc(2048);
    void *big2 = malloc(2048);
    uintptr_t big1_addr = (uintptr_t)big1;
    printf("ADDR sentinel=%p big1=%p big2=%p\n", sentinel, big1, big2);
    mi("before_free_big1");
    head("big2_before_free", big2);
    free(big1);
    head("big2_after_free", big2);
    mi("after_free_unsorted");
    void *small = malloc(100);
    printf("CHK split_from_unsorted exact_addr=%d\n", (uintptr_t)small == big1_addr);
    head("split_alloc", small);
    head("remainder_chunk", (char *)small + 112);
    head("neighbor_after_rem", big2);
    mi("after_split");
    free(small);
    free(big2);
    free(sentinel);

    printf("CASE mmap_bypass\n");
    mi("before_mmap");
    void *mm = malloc(300 * 1024);
    head("mmap_chunk", mm);
    mi("after_mmap");
    free(mm);
    mi("after_munmap");
    malloc_stats();
    return 0;
}
