#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <malloc.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* glibc 2.39 x86_64：SIZE_SZ=8，MALLOC_ALIGNMENT=16，chunk 头 16 B。
 * 请求 64 B 得到 chunk 80 B，落在 fastbin 下标 3（(80 >> 4) - 2）。 */
#define REQ_SMALL 64ULL
#define REQ_LARGE 1024ULL
#define SMALL_CHUNK 80ULL
#define TCACHE_FILL 7

/* 地址统一存成 uintptr_t，并用一个空 asm 屏障阻止编译器按生命周期分析
 * 把「已释放块的地址」当活动指针继续追踪（诊断探针需要读已释放块的 fd）。 */
static __attribute__((noinline)) uintptr_t opaque_ptr(uintptr_t x)
{
    __asm__ volatile("" : "+r"(x));
    return x;
}

static void *P(uintptr_t u)
{
    return (void *)opaque_ptr(u);
}

static uintptr_t xmalloc(size_t n)
{
    void *p = malloc(n);
    if (!p) {
        fprintf(stderr, "malloc failed\n");
        exit(1);
    }
    return opaque_ptr((uintptr_t)p);
}

static void xfree(uintptr_t u)
{
    free(P(u));
}

static uint64_t rd64(uintptr_t a)
{
    uint64_t v;
    memcpy(&v, (const void *)a, sizeof(v));
    return v;
}

static void mi(const char *tag)
{
    struct mallinfo2 m = mallinfo2();
    printf("MI   %-16s arena=%zu uordblks=%zu fordblks=%zu ordblks=%zu "
           "smblks=%zu fsmblks=%zu\n",
           tag, m.arena, m.uordblks, m.fordblks, m.ordblks,
           m.smblks, m.fsmblks);
}

/* 打印一个 chunk 的头部字段：prev_size、size 与 P 位。 */
static void head(const char *tag, uintptr_t u)
{
    uint64_t prev = rd64(u - 16);
    uint64_t raw = rd64(u - 8);
    printf("HEAD %-16s p=%p prev=0x%llx size=0x%llx cs=%llu P=%llu\n", tag,
           P(u), (unsigned long long)prev,
           (unsigned long long)raw, (unsigned long long)(raw & ~7ULL),
           (unsigned long long)(raw & 1ULL));
}

/* fastbin 的 fd 用 PROTECT_PTR(&p->fd, old) = ((uintptr_t)&p->fd >> 12) ^ old
 * 编码，&p->fd 正好是用户区起点，因此解码就是 (user >> 12) ^ fd_enc。 */
static void fdbin(const char *tag, uintptr_t u, uintptr_t expect)
{
    uintptr_t enc = (uintptr_t)rd64(u);
    uintptr_t next = (u >> 12) ^ enc;
    printf("FDBIN %-10s enc=0x%llx next=%p exp=%p ok=%d\n", tag,
           (unsigned long long)enc, P(next), P(expect),
           next == expect ? 1 : 0);
}

static int in_set(uintptr_t p, const uintptr_t *set, int n)
{
    for (int i = 0; i < n; ++i)
        if (p == set[i])
            return 1;
    return 0;
}

/* 场景一：tcache 满 7 块后，第 8、9 个 64 B 块落进 fastbin。
 * 观察 mallinfo2 的 smblks/fsmblks、fastbin 链编码与相邻块 P 位。 */
static void case_spill(void)
{
    printf("CASE spill\n");
    uintptr_t c[9];
    for (int i = 0; i < 9; ++i)
        c[i] = xmalloc(REQ_SMALL);
    printf("ADDR c0=%p c6=%p c7=%p c8=%p\n", P(c[0]), P(c[6]), P(c[7]), P(c[8]));
    mi("before_free");
    for (int i = 0; i < TCACHE_FILL; ++i)
        xfree(c[i]);
    mi("tcache_7");
    xfree(c[7]);
    mi("fastbin_1");
    xfree(c[8]);
    mi("fastbin_2");
    fdbin("c8_head", c[8], c[7] - 16);
    fdbin("c7_tail", c[7], 0);
    head("c8_next_chunk", c[8] + SMALL_CHUNK);
    struct mallinfo2 m = mallinfo2();
    printf("CHK ordblks_fastbin=%d smblks=%zu fsmblks=%zu\n",
           m.ordblks == 1 && m.smblks == 2 && m.fsmblks == 160 ? 1 : 0,
           m.smblks, m.fsmblks);
}

/* 场景二：默认参数下 fastbin 的返回顺序。
 * 先填满 tcache，再把 3 块送进 fastbin，排空 tcache 后观察返回序列。 */
static void case_lifo(void)
{
    printf("CASE lifo\n");
    uintptr_t f[10];
    for (int i = 0; i < 10; ++i)
        f[i] = xmalloc(REQ_SMALL);
    printf("ADDR f0=%p f6=%p f7=%p f8=%p f9=%p\n",
           P(f[0]), P(f[6]), P(f[7]), P(f[8]), P(f[9]));
    mi("before_free");
    for (int i = 0; i < TCACHE_FILL; ++i)
        xfree(f[i]);
    mi("tcache_7");
    for (int i = 7; i < 10; ++i)
        xfree(f[i]);
    mi("fastbin_3");
    fdbin("f9_head", f[9], f[8] - 16);
    fdbin("f8_mid", f[8], f[7] - 16);
    fdbin("f7_tail", f[7], 0);

    uintptr_t d[TCACHE_FILL];
    for (int i = 0; i < TCACHE_FILL; ++i)
        d[i] = xmalloc(REQ_SMALL);
    int drained = d[0] == f[6] && d[1] == f[5] && d[2] == f[4]
                  && d[3] == f[3] && d[4] == f[2] && d[5] == f[1]
                  && d[6] == f[0];
    printf("CHK tcache_drain_reversed=%d\n", drained);
    mi("tcache_drained");

    uintptr_t g0 = xmalloc(REQ_SMALL);
    printf("GET  g0_fastbin_head p=%p expect_f9=%p match=%d\n",
           P(g0), P(f[9]), g0 == f[9] ? 1 : 0);
    mi("after_g0");
    uintptr_t g1 = xmalloc(REQ_SMALL);
    printf("GET  g1_tcache p=%p expect_f7=%p match=%d\n",
           P(g1), P(f[7]), g1 == f[7] ? 1 : 0);
    uintptr_t g2 = xmalloc(REQ_SMALL);
    printf("GET  g2_tcache p=%p expect_f8=%p match=%d\n",
           P(g2), P(f[8]), g2 == f[8] ? 1 : 0);
    printf("CHK seq_f9_f7_f8=%d\n",
           g0 == f[9] && g1 == f[7] && g2 == f[8] ? 1 : 0);
    mi("after_g2");
}

/* 场景三：把 tcache 关掉（GLIBC_TUNABLES=glibc.malloc.tcache_count=0）后，
 * 3 块直接进 fastbin，分配顺序就是纯 fastbin 的 LIFO。 */
static void case_lifo_pure(void)
{
    printf("CASE lifo_pure\n");
    uintptr_t p[3];
    for (int i = 0; i < 3; ++i)
        p[i] = xmalloc(REQ_SMALL);
    printf("ADDR p0=%p p1=%p p2=%p\n", P(p[0]), P(p[1]), P(p[2]));
    mi("before_free");
    for (int i = 0; i < 3; ++i)
        xfree(p[i]);
    mi("fastbin_3");
    fdbin("p2_head", p[2], p[1] - 16);
    fdbin("p1_mid", p[1], p[0] - 16);
    fdbin("p0_tail", p[0], 0);
    uintptr_t g[3];
    for (int i = 0; i < 3; ++i) {
        g[i] = xmalloc(REQ_SMALL);
        printf("GET  g%d p=%p\n", i, P(g[i]));
    }
    printf("CHK pure_lifo_p2_p1_p0=%d\n",
           g[0] == p[2] && g[1] == p[1] && g[2] == p[0] ? 1 : 0);
    mi("after_gets");
}

/* 场景四：大请求触发 malloc_consolidate。
 * tcache 填满后把 3 个被 guard 隔开的 64 B 块释放进 fastbin，
 * 再发一个 1024 B 请求（nb=1040，不是 smallbin 范围），观察 fastbin 是否被清空。 */
static void case_consolidate_large(void)
{
    printf("CASE consolidate_large\n");
    uintptr_t fill[TCACHE_FILL];
    uintptr_t p[3];
    for (int i = 0; i < TCACHE_FILL; ++i)
        fill[i] = xmalloc(REQ_SMALL);
    for (int i = 0; i < 3; ++i) {
        p[i] = xmalloc(REQ_SMALL);
        (void)xmalloc(REQ_SMALL); /* guard：让 p[i] 两侧都是在用块 */
    }
    printf("ADDR p0=%p p1=%p p2=%p\n", P(p[0]), P(p[1]), P(p[2]));
    mi("before_free");
    for (int i = 0; i < TCACHE_FILL; ++i)
        xfree(fill[i]);
    for (int i = 0; i < 3; ++i)
        xfree(p[i]);
    mi("fastbin_3");
    for (int i = 0; i < TCACHE_FILL; ++i)
        fill[i] = xmalloc(REQ_SMALL);
    mi("tcache_drained");

    uintptr_t big = xmalloc(REQ_LARGE);
    printf("ADDR big=%p req=%llu\n", P(big), (unsigned long long)REQ_LARGE);
    mi("after_large");
    struct mallinfo2 m = mallinfo2();
    printf("CHK consolidated_by_large=%d smblks=%zu fsmblks=%zu ordblks=%zu\n",
           m.smblks == 0 && m.fsmblks == 0 && m.ordblks == 4 ? 1 : 0,
           m.smblks, m.fsmblks, m.ordblks);

    uintptr_t r[3];
    for (int i = 0; i < 3; ++i) {
        r[i] = xmalloc(REQ_SMALL);
        printf("GET  r%d p=%p in_p_set=%d\n", i, P(r[i]), in_set(r[i], p, 3));
    }
    printf("CHK reclaimed_from_bins=%d\n",
           in_set(r[0], p, 3) && in_set(r[1], p, 3) && in_set(r[2], p, 3)
                   && r[0] != r[1] && r[1] != r[2] && r[0] != r[2]
               ? 1 : 0);
    mi("after_reclaim");
}

/* 场景五：malloc_trim(0) 触发 malloc_consolidate。 */
static void case_trim(void)
{
    printf("CASE trim\n");
    uintptr_t fill[TCACHE_FILL];
    uintptr_t p[3];
    for (int i = 0; i < TCACHE_FILL; ++i)
        fill[i] = xmalloc(REQ_SMALL);
    for (int i = 0; i < 3; ++i) {
        p[i] = xmalloc(REQ_SMALL);
        (void)xmalloc(REQ_SMALL);
    }
    printf("ADDR p0=%p p1=%p p2=%p\n", P(p[0]), P(p[1]), P(p[2]));
    mi("before_free");
    for (int i = 0; i < TCACHE_FILL; ++i)
        xfree(fill[i]);
    for (int i = 0; i < 3; ++i)
        xfree(p[i]);
    mi("fastbin_3");

    int ret = malloc_trim(0);
    printf("TRIM ret=%d\n", ret);
    mi("after_trim");
    struct mallinfo2 m = mallinfo2();
    printf("CHK consolidated_by_trim=%d smblks=%zu fsmblks=%zu ordblks=%zu\n",
           m.smblks == 0 && m.fsmblks == 0 && m.ordblks == 4 ? 1 : 0,
           m.smblks, m.fsmblks, m.ordblks);
}

/* 场景六：tcache 满后 fastbin 链头重复释放，触发 fasttop 检查并中止（独立进程）。 */
static void case_df_fastbin(void)
{
    printf("CASE double_free_fastbin\n");
    uintptr_t q[TCACHE_FILL];
    for (int i = 0; i < TCACHE_FILL; ++i)
        q[i] = xmalloc(REQ_SMALL);
    uintptr_t p = xmalloc(REQ_SMALL);
    uintptr_t guard = xmalloc(REQ_SMALL);
    printf("ADDR p=%p guard=%p\n", P(p), P(guard));
    for (int i = 0; i < TCACHE_FILL; ++i)
        xfree(q[i]);
    mi("tcache_7");
    printf("FREE first p=%p\n", P(p));
    xfree(p);
    mi("fastbin_1");
    printf("FREE second p=%p (expect abort)\n", P(p));
    fflush(stdout);
    xfree(p);
    printf("CHK fastbin_head_df_not_aborted=1\n");
}

/* 场景七：重复释放的不是 fastbin 链头（边界）。
 * 释放 p、再释放 q、再释放 p：第二次 free(p) 时链头是 q，fasttop 的 old==p
 * 不成立，于是通过检查并形成 p->q->p 的环；之后分配会出现同一块被返回两次。 */
static void case_df_nonhead(void)
{
    printf("CASE double_free_nonhead\n");
    uintptr_t q[TCACHE_FILL];
    for (int i = 0; i < TCACHE_FILL; ++i)
        q[i] = xmalloc(REQ_SMALL);
    uintptr_t p = xmalloc(REQ_SMALL);
    uintptr_t r = xmalloc(REQ_SMALL);
    uintptr_t guard = xmalloc(REQ_SMALL);
    printf("ADDR p=%p r=%p guard=%p\n", P(p), P(r), P(guard));
    for (int i = 0; i < TCACHE_FILL; ++i)
        xfree(q[i]);
    mi("tcache_7");
    printf("FREE first p=%p\n", P(p));
    xfree(p);
    printf("FREE first r=%p\n", P(r));
    xfree(r);
    mi("fastbin_2");
    fdbin("r_head", r, p - 16);
    printf("FREE second p=%p (non-head, expect pass)\n", P(p));
    fflush(stdout);
    xfree(p);
    printf("CHK nonhead_dup_accepted=1\n");
    fdbin("p_head", p, r - 16);

    /* 注意：此时 fastbin 链成环，不再调用 mallinfo2（它会遍历整条链）。
     * 先排空 7 块 tcache，再看后续分配从 fastbin/tcache 返回什么。 */
    uintptr_t d[TCACHE_FILL];
    for (int i = 0; i < TCACHE_FILL; ++i)
        d[i] = xmalloc(REQ_SMALL);
    printf("CHK tcache_drain_ok=%d\n",
           d[0] == q[6] && d[6] == q[0] ? 1 : 0);
    uintptr_t a[4];
    for (int i = 0; i < 4; ++i) {
        a[i] = xmalloc(REQ_SMALL);
        printf("GET  a%d p=%p\n", i, P(a[i]));
    }
    int p_count = 0;
    for (int i = 0; i < 4; ++i)
        if (a[i] == p)
            p_count++;
    printf("CHK p_returned_times=%d cycle=%d\n", p_count, p_count >= 2 ? 1 : 0);
}

int main(int argc, char **argv)
{
    if (argc != 2) {
        fprintf(stderr, "usage: %s <spill|lifo|lifo_pure|consolidate_large|trim|"
                        "df_fastbin|df_nonhead>\n", argv[0]);
        return 2;
    }
    const char *c = argv[1];
    if (strcmp(c, "spill") == 0)
        case_spill();
    else if (strcmp(c, "lifo") == 0)
        case_lifo();
    else if (strcmp(c, "lifo_pure") == 0)
        case_lifo_pure();
    else if (strcmp(c, "consolidate_large") == 0)
        case_consolidate_large();
    else if (strcmp(c, "trim") == 0)
        case_trim();
    else if (strcmp(c, "df_fastbin") == 0)
        case_df_fastbin();
    else if (strcmp(c, "df_nonhead") == 0)
        case_df_nonhead();
    else {
        fprintf(stderr, "unknown case: %s\n", c);
        return 2;
    }
    return 0;
}
