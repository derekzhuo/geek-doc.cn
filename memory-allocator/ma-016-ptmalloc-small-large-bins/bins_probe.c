#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <malloc.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* glibc 2.39 x86_64：SIZE_SZ=8，MALLOC_ALIGNMENT=16，CHUNK_HDR_SZ=16。
 * 请求 200 B 得到 chunk 208 B（small bin 13）；请求 1584 B 得到 chunk 1600 B
 * （large bin 73）。探针读取空闲 chunk 用户区前 32 B 的 fd/bk/fd_nextsize/bk_nextsize。 */
#define CHUNK_HDR 16ULL
#define MINSIZE 32ULL
#define TCACHE_FILL 7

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
    memcpy(&v, (const void *)opaque_ptr(a), sizeof(v));
    return v;
}

static uintptr_t f_fd(uintptr_t u)
{
    return (uintptr_t)rd64(u);
}

static uintptr_t f_bk(uintptr_t u)
{
    return (uintptr_t)rd64(u + 8);
}

static uintptr_t f_fdns(uintptr_t u)
{
    return (uintptr_t)rd64(u + 16);
}

static uintptr_t f_bkns(uintptr_t u)
{
    return (uintptr_t)rd64(u + 24);
}

static void mi(const char *tag)
{
    struct mallinfo2 m = mallinfo2();
    printf("MI   %-18s arena=%zu uordblks=%zu fordblks=%zu ordblks=%zu "
           "smblks=%zu fsmblks=%zu\n",
           tag, m.arena, m.uordblks, m.fordblks, m.ordblks,
           m.smblks, m.fsmblks);
}

/* chunk 地址（用户指针 - 16）处打印 prev_size、size 与 P 位。 */
static void head(const char *tag, uintptr_t c)
{
    uint64_t prev = rd64(c);
    uint64_t raw = rd64(c + 8);
    printf("HEAD %-18s c=%p prev=0x%llx size=0x%llx cs=%llu P=%llu\n", tag,
           P(c), (unsigned long long)prev, (unsigned long long)raw,
           (unsigned long long)(raw & ~7ULL), (unsigned long long)(raw & 1ULL));
}

/* 打印空闲 chunk 的四个链表指针：fd/bk 与 large bin 的 fd_nextsize/bk_nextsize。 */
static void links(const char *tag, uintptr_t u)
{
    printf("LINK %-18s c=%p fd=%p bk=%p fdns=%p bkns=%p\n", tag, P(u - CHUNK_HDR),
           P(f_fd(u)), P(f_bk(u)), P(f_fdns(u)), P(f_bkns(u)));
}

static size_t req2nb(size_t req)
{
    size_t nb = (req + 8 + 15) & ~(size_t)15;
    return nb < MINSIZE ? MINSIZE : nb;
}

static size_t tidx(size_t nb)
{
    return (nb - MINSIZE + 15) / 16;
}

static size_t sidx(size_t sz)
{
    return sz >> 4; /* SMALLBIN_WIDTH=16, SMALLBIN_CORRECTION=0 */
}

static size_t lidx(size_t sz)
{
    if ((sz >> 6) <= 48)
        return 48 + (sz >> 6);
    if ((sz >> 9) <= 20)
        return 91 + (sz >> 9);
    if ((sz >> 12) <= 10)
        return 110 + (sz >> 12);
    if ((sz >> 15) <= 4)
        return 119 + (sz >> 15);
    if ((sz >> 18) <= 2)
        return 124 + (sz >> 18);
    return 126;
}

static void binfo(const char *tag, size_t req)
{
    size_t nb = req2nb(req);
    if (nb < 1024)
        printf("BIN  %-10s req=%zu nb=%zu tcache_idx=%zu smallbin_idx=%zu\n",
               tag, req, nb, tidx(nb), sidx(nb));
    else
        printf("BIN  %-10s req=%zu nb=%zu largebin_idx=%zu\n",
               tag, req, nb, lidx(nb));
}

/* 场景一：small bin 的归档与 FIFO 复用（关闭 tcache）。
 * 3 个 200 B 请求（chunk 208 B，small bin 13）带 guard 释放后先进 unsorted bin，
 * 再用一次大请求触发 unsorted 扫描归档进 small bin 13，最后三次 200 B 分配。 */
static void case_smallbin_fifo(void)
{
    printf("CASE smallbin_fifo\n");
    binfo("small", 200);
    uintptr_t t[3];
    for (int i = 0; i < 3; ++i) {
        t[i] = xmalloc(200);
        (void)xmalloc(64);
    }
    printf("ADDR t0=%p t1=%p t2=%p\n", P(t[0]), P(t[1]), P(t[2]));
    mi("before_free");
    for (int i = 0; i < 3; ++i)
        xfree(t[i]);
    mi("after_free");
    links("unsorted_t0", t[0]);
    links("unsorted_t1", t[1]);
    links("unsorted_t2", t[2]);
    uintptr_t hu = f_fd(t[0]);
    printf("CHK unsorted_links=%d\n",
           f_fd(t[1]) == t[0] - CHUNK_HDR && f_fd(t[2]) == t[1] - CHUNK_HDR
               && f_bk(t[0]) == t[1] - CHUNK_HDR
               && f_bk(t[1]) == t[2] - CHUNK_HDR && f_bk(t[2]) == hu
               && f_fd(t[0]) == hu
           ? 1
           : 0);
    head("t0_free", t[0] - CHUNK_HDR);

    uintptr_t big = xmalloc(2900);
    printf("ADDR trig_big=%p\n", P(big));
    mi("after_archive");
    links("smallbin_t0", t[0]);
    links("smallbin_t1", t[1]);
    links("smallbin_t2", t[2]);
    uintptr_t hb = f_fd(t[0]);
    printf("CHK smallbin_head_delta=%lld\n", (long long)(hb - hu));
    printf("CHK smallbin_links=%d\n",
           hb - hu == 192
               && f_fd(t[1]) == t[0] - CHUNK_HDR
               && f_fd(t[2]) == t[1] - CHUNK_HDR
               && f_bk(t[0]) == t[1] - CHUNK_HDR
               && f_bk(t[1]) == t[2] - CHUNK_HDR && f_bk(t[2]) == hb
           ? 1
           : 0);

    uintptr_t a[3];
    for (int i = 0; i < 3; ++i) {
        a[i] = xmalloc(200);
        printf("GET  a%d p=%p expect=t%d match=%d\n", i, P(a[i]), i,
               a[i] == t[i] ? 1 : 0);
    }
    printf("CHK smallbin_fifo_order=%d\n",
           a[0] == t[0] && a[1] == t[1] && a[2] == t[2] ? 1 : 0);
    mi("after_alloc");
}

/* 场景二：默认参数（tcache 7 块）下 small bin 的复用与 tcache 回灌。
 * 先释放 7 块 200 B 填满 tcache，再把 3 块 200 B 挤进 unsorted bin 并归档到
 * small bin 13；随后 10 次 200 B 分配：前 7 次吃 tcache，第 8 次从 small bin
 * 尾取最老块并把余下两块拉进 tcache。 */
static void case_smallbin_tcache_stash(void)
{
    printf("CASE smallbin_tcache_stash\n");
    binfo("small", 200);
    uintptr_t fill[TCACHE_FILL], t[3];
    for (int i = 0; i < TCACHE_FILL; ++i)
        fill[i] = xmalloc(200);
    for (int i = 0; i < 3; ++i) {
        t[i] = xmalloc(200);
        (void)xmalloc(64);
    }
    printf("ADDR fill0=%p fill6=%p t0=%p t1=%p t2=%p\n",
           P(fill[0]), P(fill[6]), P(t[0]), P(t[1]), P(t[2]));
    mi("before_free");
    for (int i = 0; i < TCACHE_FILL; ++i)
        xfree(fill[i]);
    mi("tcache_full");
    for (int i = 0; i < 3; ++i)
        xfree(t[i]);
    mi("after_target_free");
    links("unsorted_t0", t[0]);
    uintptr_t hu = f_fd(t[0]);

    uintptr_t big = xmalloc(2900);
    printf("ADDR trig_big=%p\n", P(big));
    mi("after_archive");
    links("smallbin_t0", t[0]);
    links("smallbin_t1", t[1]);
    links("smallbin_t2", t[2]);
    uintptr_t hb = f_fd(t[0]);
    printf("CHK smallbin_head_delta=%lld\n", (long long)(hb - hu));
    printf("CHK smallbin_links=%d\n",
           hb - hu == 192 && f_fd(t[1]) == t[0] - CHUNK_HDR
               && f_fd(t[2]) == t[1] - CHUNK_HDR
               && f_bk(t[0]) == t[1] - CHUNK_HDR
               && f_bk(t[1]) == t[2] - CHUNK_HDR && f_bk(t[2]) == hb
           ? 1
           : 0);

    struct mallinfo2 m_arch = mallinfo2();
    struct mallinfo2 m8 = mallinfo2();
    uintptr_t seq[10];
    for (int i = 0; i < 10; ++i) {
        seq[i] = xmalloc(200);
        printf("GET  seq%d p=%p\n", i, P(seq[i]));
        if (i == 7) {
            mi("after_8th");
            m8 = mallinfo2();
        }
    }
    int drain = 1;
    for (int i = 0; i < TCACHE_FILL; ++i)
        if (seq[i] != fill[TCACHE_FILL - 1 - i])
            drain = 0;
    printf("CHK tcache_lifo_drain=%d\n", drain);
    printf("CHK smallbin_fifo_first=%d\n", seq[7] == t[0] ? 1 : 0);
    printf("CHK stash_returns_t2_t1=%d\n",
           seq[8] == t[2] && seq[9] == t[1] ? 1 : 0);
    mi("after_10th");
    struct mallinfo2 m10 = mallinfo2();
    printf("CHK stash_accounting=%d\n",
           m8.ordblks == 1 && m8.uordblks == m_arch.uordblks + 624
                   && m8.fordblks + 624 == m_arch.fordblks
                   && m10.ordblks == m8.ordblks
                   && m10.uordblks == m8.uordblks
               ? 1
               : 0);
}

/* 场景三：large bin 的有序链表与 fd_nextsize/bk_nextsize（关闭 tcache）。
 * 4 块（1632、1600、1648、1632 重复）按 L0..L3 顺序释放后先落 unsorted bin
 * （此时 fd_nextsize/bk_nextsize 为 NULL），大请求触发归档到 large bin 73，
 * 观察 fd/bk 按尺寸降序、nextsize 跳表只留每种尺寸一个代表、同尺寸第二个块
 * 的 nextsize 为 NULL，以及 best-fit 为什么返回重复块。 */
static void case_largebin_sort_nextsize(void)
{
    printf("CASE largebin_sort_nextsize\n");
    binfo("l_1600", 1584);
    binfo("l_1632", 1616);
    binfo("l_1648", 1632);
    uintptr_t L[4];
    L[0] = xmalloc(1616); /* 1632 */
    (void)xmalloc(64);
    L[1] = xmalloc(1584); /* 1600 */
    (void)xmalloc(64);
    L[2] = xmalloc(1632); /* 1648 */
    (void)xmalloc(64);
    L[3] = xmalloc(1616); /* 1632 重复 */
    (void)xmalloc(64);
    printf("ADDR L0=%p L1=%p L2=%p L3=%p\n",
           P(L[0]), P(L[1]), P(L[2]), P(L[3]));
    mi("before_free");
    for (int i = 0; i < 4; ++i)
        xfree(L[i]);
    mi("after_free");
    links("unsorted_L0", L[0]);
    links("unsorted_L1", L[1]);
    links("unsorted_L2", L[2]);
    links("unsorted_L3", L[3]);
    uintptr_t C0 = L[0] - CHUNK_HDR, C1 = L[1] - CHUNK_HDR;
    uintptr_t C2 = L[2] - CHUNK_HDR, C3 = L[3] - CHUNK_HDR;
    uintptr_t hu = f_fd(L[0]);
    printf("CHK unsorted_links=%d\n",
           f_fd(L[1]) == C0 && f_fd(L[2]) == C1 && f_fd(L[3]) == C2
                   && f_bk(L[0]) == C1 && f_bk(L[1]) == C2
                   && f_bk(L[2]) == C3 && f_bk(L[3]) == hu
               ? 1
               : 0);
    printf("CHK unsorted_nextsize_null=%d\n",
           f_fdns(L[0]) == 0 && f_bkns(L[0]) == 0 && f_fdns(L[1]) == 0
                   && f_bkns(L[1]) == 0 && f_fdns(L[2]) == 0
                   && f_bkns(L[2]) == 0 && f_fdns(L[3]) == 0
                   && f_bkns(L[3]) == 0
               ? 1
               : 0);

    uintptr_t big = xmalloc(2900);
    printf("ADDR trig_big=%p\n", P(big));
    mi("after_archive");
    links("largebin_L2", L[2]);
    links("largebin_L0", L[0]);
    links("largebin_L3", L[3]);
    links("largebin_L1", L[1]);
    uintptr_t hb = f_fd(L[1]); /* L1 是最小块（last），其 fd 指向 large bin 头 */
    printf("CHK largebin_head_delta=%lld\n", (long long)(hb - hu));
    printf("CHK largebin_order=%d\n",
           hb - hu == 1152
                   && f_fd(L[2]) == C0 && f_bk(L[2]) == hb
                   && f_fd(L[0]) == C3 && f_bk(L[0]) == C2
                   && f_fd(L[3]) == C1 && f_bk(L[3]) == C0
                   && f_fd(L[1]) == hb && f_bk(L[1]) == C3
               ? 1
               : 0);
    printf("CHK nextsize_links=%d\n",
           f_fdns(L[2]) == C0 && f_bkns(L[2]) == C1
                   && f_fdns(L[0]) == C1 && f_bkns(L[0]) == C2
                   && f_fdns(L[1]) == C2 && f_bkns(L[1]) == C0
               ? 1
               : 0);
    printf("CHK dup_nextsize_null=%d\n",
           f_fdns(L[3]) == 0 && f_bkns(L[3]) == 0 ? 1 : 0);

    uintptr_t r1 = xmalloc(1604); /* nb=1616：best-fit 命中 1632 */
    printf("GET  r1_bestfit p=%p expect_L3=%p match=%d\n", P(r1), P(L[3]),
           r1 == L[3] ? 1 : 0);
    printf("CHK bestfit_second_pos=%d\n", r1 == L[3] ? 1 : 0);
    head("r1_header", r1 - CHUNK_HDR);
    mi("after_r1");
    links("after_r1_L2", L[2]);
    links("after_r1_L0", L[0]);
    links("after_r1_L1", L[1]);
    printf("CHK nextsize_after_r1=%d\n",
           f_fd(L[2]) == C0 && f_bk(L[2]) == hb
                   && f_fd(L[0]) == C1 && f_bk(L[0]) == C2
                   && f_fd(L[1]) == hb && f_bk(L[1]) == C0
                   && f_fdns(L[2]) == C0 && f_bkns(L[2]) == C1
                   && f_fdns(L[0]) == C1 && f_bkns(L[0]) == C2
                   && f_fdns(L[1]) == C2 && f_bkns(L[1]) == C0
               ? 1
               : 0);

    uintptr_t r2 = xmalloc(1584); /* nb=1600：精确取最小块 */
    printf("GET  r2_exact   p=%p expect_L1=%p match=%d\n", P(r2), P(L[1]),
           r2 == L[1] ? 1 : 0);
    printf("CHK exact_take_smallest=%d\n", r2 == L[1] ? 1 : 0);
    mi("after_r2");
    links("after_r2_L2", L[2]);
    links("after_r2_L0", L[0]);
    printf("CHK nextsize_reroute=%d\n",
           f_fd(L[2]) == C0 && f_bk(L[2]) == hb
                   && f_fd(L[0]) == hb && f_bk(L[0]) == C2
                   && f_fdns(L[2]) == C0 && f_bkns(L[2]) == C0
                   && f_fdns(L[0]) == C2 && f_bkns(L[0]) == C2
               ? 1
               : 0);
}

/* 场景四：large bin 的 best-fit 切分与余块回 unsorted bin（关闭 tcache）。
 * 两个大块 3072 与 3120 归档到 large bin 96 后，用 3088 的请求切走 3120，
 * 留下 32 B 余块进 unsorted bin，再用 16 B 请求从余块取回。 */
static void case_largebin_split(void)
{
    printf("CASE largebin_split\n");
    binfo("l_3072", 3064);
    binfo("l_3120", 3112);
    binfo("l_3088", 3076);
    uintptr_t M = xmalloc(3064);
    (void)xmalloc(64);
    uintptr_t B = xmalloc(3112);
    (void)xmalloc(64);
    printf("ADDR M=%p B=%p\n", P(M), P(B));
    mi("before_free");
    xfree(M);
    xfree(B);
    mi("after_free");
    links("unsorted_M", M);
    links("unsorted_B", B);
    uintptr_t hu = f_fd(M);
    uintptr_t cm = M - CHUNK_HDR, cb = B - CHUNK_HDR;
    printf("CHK unsorted_links=%d\n",
           f_fd(B) == cm && f_fd(M) == hu && f_bk(B) == hu && f_bk(M) == cb
               ? 1
               : 0);

    uintptr_t big = xmalloc(4000);
    printf("ADDR trig_big=%p\n", P(big));
    mi("after_archive");
    links("largebin_B", B);
    links("largebin_M", M);
    uintptr_t hb = f_fd(M);
    printf("CHK largebin_head_delta=%lld\n", (long long)(hb - hu));
    printf("CHK largebin_links=%d\n",
           hb - hu == 1520
                   && f_fd(B) == cm && f_bk(B) == hb
                   && f_fd(M) == hb && f_bk(M) == cb
                   && f_fdns(B) == cm && f_bkns(B) == cm
                   && f_fdns(M) == cb && f_bkns(M) == cb
               ? 1
               : 0);

    uintptr_t r = xmalloc(3076); /* nb=3088：切 3120 块 */
    printf("GET  r_bestfit_split p=%p expect_B=%p match=%d\n", P(r), P(B),
           r == B ? 1 : 0);
    printf("CHK split_take_B=%d\n", r == B ? 1 : 0);
    head("r_header", r - CHUNK_HDR);
    uintptr_t rem_c = cb + 3088;
    head("split_remainder", rem_c);
    uintptr_t rem_u = rem_c + CHUNK_HDR;
    links("split_rem", rem_u);
    printf("CHK split_remainder_size=%d\n",
           (rd64(rem_c + 8) & ~7ULL) == 32 ? 1 : 0);
    printf("CHK split_remainder_unsorted=%d\n",
           f_fd(rem_u) == hu && f_bk(rem_u) == hu ? 1 : 0);
    mi("after_split");

    uintptr_t r16 = xmalloc(16); /* nb=32：从余块取 */
    printf("GET  r16_small p=%p expect_rem=%p match=%d\n", P(r16), P(rem_u),
           r16 == rem_u ? 1 : 0);
    printf("CHK small_reused_remainder=%d\n", r16 == rem_u ? 1 : 0);
    head("r16_header", r16 - CHUNK_HDR);
    links("remaining_M", M);
    printf("CHK remaining_M=%d\n",
           f_fd(M) == hb && f_bk(M) == hb && f_fdns(M) == cm
                   && f_bkns(M) == cm
               ? 1
               : 0);
    mi("after_small");
}

int main(int argc, char **argv)
{
    if (argc != 2) {
        fprintf(stderr,
                "usage: %s <smallbin_fifo|smallbin_tcache_stash|"
                "largebin_sort_nextsize|largebin_split>\n",
                argv[0]);
        return 2;
    }
    const char *c = argv[1];
    if (strcmp(c, "smallbin_fifo") == 0)
        case_smallbin_fifo();
    else if (strcmp(c, "smallbin_tcache_stash") == 0)
        case_smallbin_tcache_stash();
    else if (strcmp(c, "largebin_sort_nextsize") == 0)
        case_largebin_sort_nextsize();
    else if (strcmp(c, "largebin_split") == 0)
        case_largebin_split();
    else {
        fprintf(stderr, "unknown case: %s\n", c);
        return 2;
    }
    return 0;
}
