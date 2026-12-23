#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dlfcn.h>
#include <link.h>
#include <malloc.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* glibc 2.39 / x86_64：SIZE_SZ=8，MALLOC_ALIGNMENT=16，CHUNK_HDR=16，MINSIZE=32。
 * 请求 200 B → chunk 208 B（small bin 13）；1584 B → 1600 B（large bin 73）；
 * 1632 B → 1648 B（large bin 73）；3064 B → 3072 B（large bin 96）。
 *
 * main_arena 字段相对 unsorted 链头 U 的偏移：
 *   U = bin_at(&main_arena, 1) = &bins[0] - 16 = &main_arena + 96（也就是 top 字段的位置）
 *   U + 0   = top
 *   U + 8   = last_remainder
 *   U + 16  = bins[0]（U->fd）
 *   U + 24  = bins[1]（U->bk）
 *   U + 2048= binmap[0]（main_arena + 2144；每 32 个桶一个 32 位字）
 * 这些偏移由 struct malloc_state 的字段位置算出，测试前先确认 binmap 初值为 0。 */
#define CHUNK_HDR 16ULL
#define MINSIZE 32ULL
#define OFF_LAST_REM 8ULL
#define OFF_BINS0_FD 16ULL
#define OFF_BINS1_BK 24ULL
#define OFF_BINMAP 2048ULL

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

static uint32_t rd32(uintptr_t a)
{
    uint32_t v;
    memcpy(&v, (const void *)opaque_ptr(a), sizeof(v));
    return v;
}

/* 空闲 chunk 用户区：fd=+0、bk=+8、fd_nextsize=+16、bk_nextsize=+24 */
static uintptr_t f_fd(uintptr_t u) { return (uintptr_t)rd64(u); }
static uintptr_t f_bk(uintptr_t u) { return (uintptr_t)rd64(u + 8); }
static uintptr_t f_fdns(uintptr_t u) { return (uintptr_t)rd64(u + 16); }
static uintptr_t f_bkns(uintptr_t u) { return (uintptr_t)rd64(u + 24); }

/* unsorted 链头 U 兼作 chunk 视图：U->fd 在 U+16，U->bk 在 U+24 */
static uintptr_t h_fd(uintptr_t hu) { return (uintptr_t)rd64(hu + OFF_BINS0_FD); }
static uintptr_t h_bk(uintptr_t hu) { return (uintptr_t)rd64(hu + OFF_BINS1_BK); }
static uintptr_t last_rem(uintptr_t hu) { return (uintptr_t)rd64(hu + OFF_LAST_REM); }
static uint32_t binmap_word(uintptr_t hu, int block)
{
    return rd32(hu + OFF_BINMAP + (uintptr_t)block * 4);
}

struct libc_ctx {
    uintptr_t addr;
    int found;
    uintptr_t base;
    uintptr_t off;
};

static int libc_cb(struct dl_phdr_info *info, size_t size, void *data)
{
    (void)size;
    struct libc_ctx *c = (struct libc_ctx *)data;
    const char *nm = info->dlpi_name ? info->dlpi_name : "";
    if (strstr(nm, "libc.so.6") == NULL)
        return 0;
    c->base = (uintptr_t)info->dlpi_addr;
    for (int i = 0; i < info->dlpi_phnum; ++i) {
        const ElfW(Phdr) *ph = &info->dlpi_phdr[i];
        if (ph->p_type != PT_LOAD)
            continue;
        uintptr_t st = c->base + (uintptr_t)ph->p_vaddr;
        uintptr_t en = st + (uintptr_t)ph->p_memsz;
        if (c->addr >= st && c->addr < en) {
            c->found = 1;
            c->off = c->addr - c->base;
            break;
        }
    }
    return 1;
}

/* unsorted 链头落在 libc 的映射段里（main_arena），而不是堆区 */
static int addr_in_libc(uintptr_t a, uintptr_t *off, uintptr_t *base)
{
    struct libc_ctx c = { a, 0, 0, 0 };
    dl_iterate_phdr(libc_cb, &c);
    if (off)
        *off = c.off;
    if (base)
        *base = c.base;
    return c.found;
}

static void mi(const char *tag)
{
    struct mallinfo2 m = mallinfo2();
    printf("MI   %-18s arena=%zu uordblks=%zu fordblks=%zu ordblks=%zu "
           "smblks=%zu fsmblks=%zu\n",
           tag, m.arena, m.uordblks, m.fordblks, m.ordblks,
           m.smblks, m.fsmblks);
}

/* chunk 地址（用户指针 - 16）处打印 prev_size、size 与 P 位 */
static void head(const char *tag, uintptr_t c)
{
    uint64_t prev = rd64(c);
    uint64_t raw = rd64(c + 8);
    printf("HEAD %-16s c=%p prev=0x%llx size=0x%llx cs=%llu P=%llu\n", tag,
           P(c), (unsigned long long)prev, (unsigned long long)raw,
           (unsigned long long)(raw & ~7ULL), (unsigned long long)(raw & 1ULL));
}

/* 打印空闲 chunk 的四个链表指针 */
static void links(const char *tag, uintptr_t u)
{
    printf("LINK %-14s c=%p fd=%p bk=%p fdns=%p bkns=%p\n", tag, P(u - CHUNK_HDR),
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
        printf("BIN  %-10s req=%zu nb=%zu tcache_idx=%zu largebin_idx=%zu\n",
               tag, req, nb, tidx(nb), lidx(nb));
}

/* 场景一：free 把 chunk 插到 unsorted bin 链头（fd 侧），链头指针指向 main_arena。
 * tcache 已关闭；3 块依次释放 A(208) → B(1600) → C(3072)，
 * 观察每次插入后的 fd/bk、链头在 libc 映射内、大块 nextsize 被置 NULL、后邻脚部字段。 */
static void case_unsorted_insert(void)
{
    printf("CASE unsorted_insert\n");
    binfo("small_200", 200);
    binfo("large_1584", 1584);
    binfo("large_3064", 3064);
    uintptr_t A = xmalloc(200);
    uintptr_t gA = xmalloc(64);
    uintptr_t B = xmalloc(1584);
    uintptr_t gB = xmalloc(64);
    uintptr_t C = xmalloc(3064);
    uintptr_t gC = xmalloc(64);
    (void)gA;
    (void)gB;
    printf("ADDR A=%p B=%p C=%p\n", P(A), P(B), P(C));
    struct mallinfo2 m0 = mallinfo2();
    mi("before_free");

    xfree(A);
    uintptr_t hu = f_fd(A);
    links("unsorted_A", A);
    printf("CHK single_insert=%d\n",
           f_fd(A) == hu && f_bk(A) == hu
                   && h_fd(hu) == A - CHUNK_HDR && h_bk(hu) == A - CHUNK_HDR
               ? 1
               : 0);

    xfree(B);
    links("unsorted_B", B);
    printf("CHK head_insert_B=%d\n",
           f_fd(B) == A - CHUNK_HDR && f_bk(B) == hu
                   && f_bk(A) == B - CHUNK_HDR && h_fd(hu) == B - CHUNK_HDR
                   && h_bk(hu) == A - CHUNK_HDR
               ? 1
               : 0);

    xfree(C);
    links("unsorted_C", C);
    uintptr_t cA = A - CHUNK_HDR, cB = B - CHUNK_HDR, cC = C - CHUNK_HDR;
    printf("CHK unsorted_links=%d\n",
           f_fd(C) == cB && f_fd(B) == cA && f_fd(A) == hu
                   && f_bk(C) == hu && f_bk(B) == cC && f_bk(A) == cB
                   && h_fd(hu) == cC && h_bk(hu) == cA
               ? 1
               : 0);
    printf("CHK nextsize_null_large=%d\n",
           f_fdns(B) == 0 && f_bkns(B) == 0 && f_fdns(C) == 0 && f_bkns(C) == 0
               ? 1
               : 0);

    uintptr_t off = 0, base = 0;
    int inl = addr_in_libc(hu, &off, &base);
    printf("LIBC libc_base=%p unsorted_head=%p off=0x%llx\n",
           P(base), P(hu), (unsigned long long)off);
    printf("CHK unsorted_head_in_libc=%d\n", inl);

    struct mallinfo2 m1 = mallinfo2();
    mi("after_free");
    printf("CHK unsorted_accounting=%d\n",
           m1.uordblks + 4880 == m0.uordblks
                   && m1.fordblks == m0.fordblks + 4880
                   && m1.ordblks == m0.ordblks + 3
               ? 1
               : 0);

    head("A_header", cA);
    head("B_header", cB);
    head("C_header", cC);
    uintptr_t gCc = gC - CHUNK_HDR;
    head("guard_after_C", gCc);
    printf("CHK footer_after_free=%d\n",
           rd64(gCc) == 3072 && (rd64(gCc + 8) & 1ULL) == 0 ? 1 : 0);
}

/* 场景二：下一次 malloc 扫描 unsorted，尺寸正好等于 nb 时直接取走并立即返回。
 * 释放 S(208)、L(1600) 后链上 U.bk 是最老的 S；malloc(200) 精确命中 S 即返回，
 * 排在后面的 L 留在 unsorted bin 没被动过；随后 malloc(1584) 再命中 L。 */
static void case_exact_hit(void)
{
    printf("CASE exact_hit\n");
    binfo("small_200", 200);
    binfo("large_1584", 1584);
    uintptr_t S = xmalloc(200);
    uintptr_t gS = xmalloc(64);
    uintptr_t L = xmalloc(1584);
    uintptr_t gL = xmalloc(64);
    (void)gS;
    (void)gL;
    printf("ADDR S=%p L=%p\n", P(S), P(L));
    struct mallinfo2 m0 = mallinfo2();
    mi("before_free");

    xfree(S);
    xfree(L);
    uintptr_t hu = f_fd(S);
    uintptr_t cS = S - CHUNK_HDR, cL = L - CHUNK_HDR;
    links("unsorted_S", S);
    links("unsorted_L", L);
    printf("CHK unsorted_links=%d\n",
           f_fd(L) == cS && f_bk(L) == hu
                   && f_fd(S) == hu && f_bk(S) == cL
                   && h_fd(hu) == cL && h_bk(hu) == cS
               ? 1
               : 0);
    mi("after_free");

    struct mallinfo2 m1 = mallinfo2();
    uintptr_t rS = xmalloc(200);
    struct mallinfo2 m2 = mallinfo2();
    printf("GET  r_exact_small p=%p expect_S=%p match=%d\n", P(rS), P(S),
           rS == S ? 1 : 0);
    printf("CHK exact_hit_small=%d\n", rS == S ? 1 : 0);
    links("remaining_L", L);
    printf("CHK remaining_still_unsorted=%d\n",
           f_fd(L) == hu && f_bk(L) == hu
                   && h_fd(hu) == cL && h_bk(hu) == cL
               ? 1
               : 0);
    printf("CHK scan_stops_after_exact=%d\n",
           m2.ordblks + 1 == m1.ordblks && m2.uordblks == m1.uordblks + 208
               ? 1
               : 0);
    mi("after_exact_small");

    uintptr_t rL = xmalloc(1584);
    printf("GET  r_exact_large p=%p expect_L=%p match=%d\n", P(rL), P(L),
           rL == L ? 1 : 0);
    printf("CHK exact_hit_large=%d\n", rL == L ? 1 : 0);
    printf("CHK unsorted_empty=%d\n",
           h_fd(hu) == hu && h_bk(hu) == hu ? 1 : 0);
    mi("after_exact_large");
    (void)m0;
}

/* 场景三：下一次 malloc 尺寸不匹配，扫描 unsorted 时按尺寸归档并 mark_bin。
 * 释放 S(208)、L1(1600)、L2(1648)，扫描顺序为 S → L1 → L2；
 * malloc(2900)（nb=2912）把它们分别归档到 small bin 13 / large bin 73，
 * binmap 置上 13 号与 73 号位；随后三次分配分别从 small bin / large bin 取回。 */
static void case_archive_flow(void)
{
    printf("CASE archive_flow\n");
    binfo("small_200", 200);
    binfo("large_1584", 1584);
    binfo("large_1632", 1632);
    binfo("trig_2900", 2900);
    uintptr_t S = xmalloc(200);
    uintptr_t gS = xmalloc(64);
    uintptr_t L1 = xmalloc(1584);
    uintptr_t gL1 = xmalloc(64);
    uintptr_t L2 = xmalloc(1632);
    uintptr_t gL2 = xmalloc(64);
    (void)gS;
    (void)gL1;
    (void)gL2;
    printf("ADDR S=%p L1=%p L2=%p\n", P(S), P(L1), P(L2));
    mi("before_free");

    xfree(S);
    xfree(L1);
    xfree(L2);
    uintptr_t hu = f_fd(S);
    uintptr_t cS = S - CHUNK_HDR, cL1 = L1 - CHUNK_HDR, cL2 = L2 - CHUNK_HDR;
    links("unsorted_S", S);
    links("unsorted_L1", L1);
    links("unsorted_L2", L2);
    printf("CHK unsorted_links=%d\n",
           f_fd(L2) == cL1 && f_fd(L1) == cS && f_fd(S) == hu
                   && f_bk(L2) == hu && f_bk(L1) == cL2 && f_bk(S) == cL1
                   && h_fd(hu) == cL2 && h_bk(hu) == cS
               ? 1
               : 0);
    printf("CHK unsorted_nextsize_null=%d\n",
           f_fdns(L1) == 0 && f_bkns(L1) == 0 && f_fdns(L2) == 0 && f_bkns(L2) == 0
               ? 1
               : 0);
    uint32_t b0 = binmap_word(hu, 0), b1 = binmap_word(hu, 1);
    uint32_t b2 = binmap_word(hu, 2), b3 = binmap_word(hu, 3);
    printf("BINMAP before   w0=0x%08x w1=0x%08x w2=0x%08x w3=0x%08x\n", b0, b1, b2, b3);
    mi("after_free");

    uintptr_t trig = xmalloc(2900);
    printf("ADDR trig=%p\n", P(trig));
    mi("after_archive");
    links("smallbin_S", S);
    links("largebin_L2", L2);
    links("largebin_L1", L1);
    uintptr_t hs = f_fd(S);
    uintptr_t hl = f_fd(L1); /* L1 是 bin 73 最小块（last），fd 指向 large bin 头 */
    printf("CHK smallbin_head_delta=%lld\n", (long long)(hs - hu));
    printf("CHK smallbin_links=%d\n",
           hs - hu == 192 && f_fd(S) == hs && f_bk(S) == hs ? 1 : 0);
    printf("CHK largebin_head_delta=%lld\n", (long long)(hl - hu));
    printf("CHK largebin_links=%d\n",
           hl - hu == 1152
                   && f_fd(L2) == cL1 && f_bk(L2) == hl
                   && f_fd(L1) == hl && f_bk(L1) == cL2
               ? 1
               : 0);
    printf("CHK largebin_nextsize=%d\n",
           f_fdns(L2) == cL1 && f_bkns(L2) == cL1
                   && f_fdns(L1) == cL2 && f_bkns(L1) == cL2
               ? 1
               : 0);
    uint32_t a0 = binmap_word(hu, 0), a1 = binmap_word(hu, 1);
    uint32_t a2 = binmap_word(hu, 2), a3 = binmap_word(hu, 3);
    printf("BINMAP archive  w0=0x%08x w1=0x%08x w2=0x%08x w3=0x%08x\n", a0, a1, a2, a3);
    printf("CHK binmap_marks=%d\n",
           a0 == (1U << 13) && a1 == 0 && a2 == (1U << 9) && a3 == 0 ? 1 : 0);

    uintptr_t rS = xmalloc(200);
    printf("GET  r_small_bin p=%p expect_S=%p match=%d\n", P(rS), P(S),
           rS == S ? 1 : 0);
    printf("CHK smallbin_fifo_reuse=%d\n", rS == S ? 1 : 0);
    mi("after_rsmall");
    uintptr_t rL1 = xmalloc(1584);
    printf("GET  r_large_min p=%p expect_L1=%p match=%d\n", P(rL1), P(L1),
           rL1 == L1 ? 1 : 0);
    uintptr_t rL2 = xmalloc(1632);
    printf("GET  r_large_max p=%p expect_L2=%p match=%d\n", P(rL2), P(L2),
           rL2 == L2 ? 1 : 0);
    printf("CHK largebin_bestfit_reuse=%d\n", rL1 == L1 && rL2 == L2 ? 1 : 0);
    uint32_t c0 = binmap_word(hu, 0), c2 = binmap_word(hu, 2);
    printf("CHK binmap_stale_after_take=%d\n",
           c0 == (1U << 13) && c2 == (1U << 9) ? 1 : 0);
    mi("after_reuse");
    (void)trig;
}

/* 场景四：last_remainder 命中路径（关闭 tcache）。
 * 1) 释放 1600 B 大块 L，用 malloc(2900) 触发归档到 large bin 73；
 * 2) 再发小块请求 malloc(200)：small bin 13 为空，binmap 扫描发现 bin 73，
 *    从 1600 B 块切走 208 B，余下 1392 B 回 unsorted bin 并被记为 last_remainder；
 * 3) 连续两次 malloc(100)（nb=112）都在 unsorted 扫描里直接命中 last_remainder，
 *    余块 1392 → 1280 → 1168；
 * 4) malloc(1160)（nb=1168）精确取走最后的余块。 */
static void case_last_remainder(void)
{
    printf("CASE last_remainder\n");
    binfo("large_1584", 1584);
    binfo("trig_2900", 2900);
    binfo("small_200", 200);
    binfo("small_100", 100);
    uintptr_t L = xmalloc(1584);
    uintptr_t gL = xmalloc(64);
    (void)gL;
    printf("ADDR L=%p\n", P(L));
    mi("before_free");
    xfree(L);
    uintptr_t hu = f_fd(L);
    uintptr_t cL = L - CHUNK_HDR;
    links("unsorted_L", L);
    printf("CHK unsorted_single=%d\n",
           f_fd(L) == hu && f_bk(L) == hu && h_fd(hu) == cL && h_bk(hu) == cL
               ? 1
               : 0);
    printf("CHK last_rem_init_null=%d\n", last_rem(hu) == 0 ? 1 : 0);
    mi("after_free");

    uintptr_t trig = xmalloc(2900);
    printf("ADDR trig=%p\n", P(trig));
    mi("after_archive");
    links("largebin_L", L);
    uintptr_t hl = f_fd(L);
    printf("CHK largebin_head_delta=%lld\n", (long long)(hl - hu));
    printf("CHK largebin_links=%d\n",
           hl - hu == 1152 && f_fd(L) == hl && f_bk(L) == hl
                   && f_fdns(L) == cL && f_bkns(L) == cL
               ? 1
               : 0);

    uintptr_t r1 = xmalloc(200); /* nb=208：从 binmap 找到 bin 73，切 1600 块 */
    printf("GET  r_cut_large p=%p expect_L=%p match=%d\n", P(r1), P(L),
           r1 == L ? 1 : 0);
    printf("CHK binmap_cut_from_large=%d\n", r1 == L ? 1 : 0);
    uintptr_t rem1_c = cL + 208;
    uintptr_t rem1_u = rem1_c + CHUNK_HDR;
    head("rem1_header", rem1_c);
    links("unsorted_rem1", rem1_u);
    printf("CHK rem1_size=%d\n", (rd64(rem1_c + 8) & ~7ULL) == 1392 ? 1 : 0);
    printf("CHK rem1_links=%d\n",
           f_fd(rem1_u) == hu && f_bk(rem1_u) == hu
                   && h_fd(hu) == rem1_c && h_bk(hu) == rem1_c
               ? 1
               : 0);
    printf("CHK rem1_nextsize_null=%d\n",
           f_fdns(rem1_u) == 0 && f_bkns(rem1_u) == 0 ? 1 : 0);
    printf("CHK last_rem_set=%d\n", last_rem(hu) == rem1_c ? 1 : 0);
    uint32_t b0 = binmap_word(hu, 0), b1 = binmap_word(hu, 1);
    uint32_t b2 = binmap_word(hu, 2), b3 = binmap_word(hu, 3);
    printf("BINMAP after_cut w0=0x%08x w1=0x%08x w2=0x%08x w3=0x%08x\n", b0, b1, b2, b3);
    printf("CHK binmap_bit73_kept=%d\n",
           b0 == 0 && b1 == 0 && b2 == (1U << 9) && b3 == 0 ? 1 : 0);
    mi("after_cut_small");

    uintptr_t r2 = xmalloc(100); /* nb=112：命中 last_remainder，1392 → 1280 */
    printf("GET  r_last_rem p=%p expect_rem1=%p match=%d\n", P(r2), P(rem1_u),
           r2 == rem1_u ? 1 : 0);
    printf("CHK last_rem_hit=%d\n", r2 == rem1_u ? 1 : 0);
    uintptr_t rem2_c = rem1_c + 112;
    uintptr_t rem2_u = rem2_c + CHUNK_HDR;
    head("rem2_header", rem2_c);
    links("unsorted_rem2", rem2_u);
    printf("CHK rem2_links=%d\n",
           f_fd(rem2_u) == hu && f_bk(rem2_u) == hu
                   && h_fd(hu) == rem2_c && h_bk(hu) == rem2_c
               ? 1
               : 0);
    printf("CHK last_rem_advances=%d\n",
           last_rem(hu) == rem2_c && (rd64(rem2_c + 8) & ~7ULL) == 1280
                   && f_fdns(rem2_u) == 0 && f_bkns(rem2_u) == 0
               ? 1
               : 0);
    mi("after_last_rem");

    uintptr_t r3 = xmalloc(100); /* nb=112：再次命中 last_remainder，1280 → 1168 */
    printf("GET  r_last_rem2 p=%p expect_rem2=%p match=%d\n", P(r3), P(rem2_u),
           r3 == rem2_u ? 1 : 0);
    uintptr_t rem3_c = rem2_c + 112;
    uintptr_t rem3_u = rem3_c + CHUNK_HDR;
    head("rem3_header", rem3_c);
    links("unsorted_rem3", rem3_u);
    printf("CHK last_rem_chain=%d\n",
           r3 == rem2_u && last_rem(hu) == rem3_c
                   && (rd64(rem3_c + 8) & ~7ULL) == 1168
                   && f_fd(rem3_u) == hu && f_bk(rem3_u) == hu
                   && h_fd(hu) == rem3_c && h_bk(hu) == rem3_c
               ? 1
               : 0);
    mi("after_last_rem2");

    uintptr_t r4 = xmalloc(1160); /* nb=1168：精确取走最后余块 */
    printf("GET  r_exact_rem p=%p expect_rem3=%p match=%d\n", P(r4), P(rem3_u),
           r4 == rem3_u ? 1 : 0);
    printf("CHK exact_take_rem3=%d\n", r4 == rem3_u ? 1 : 0);
    printf("CHK unsorted_empty=%d\n",
           h_fd(hu) == hu && h_bk(hu) == hu ? 1 : 0);
    mi("after_exact_rem");
    (void)trig;
}

/* 场景五：默认 tcache（每桶 7 块）下 tcache 挡住小块、挡不住大块。
 * 200 B（chunk 208）释放后留在 tcache，mallinfo2 纹丝不动；
 * 1584 B（chunk 1600）超出 tcache 覆盖范围（chunk ≤1040），照常合并不做、进 unsorted bin。 */
static void case_tcache_gate(void)
{
    printf("CASE tcache_gate\n");
    binfo("small_200", 200);
    binfo("large_1584", 1584);
    uintptr_t S = xmalloc(200);
    uintptr_t gS = xmalloc(64);
    uintptr_t L = xmalloc(1584);
    uintptr_t gL = xmalloc(64);
    (void)gS;
    (void)gL;
    printf("ADDR S=%p L=%p\n", P(S), P(L));
    struct mallinfo2 m0 = mallinfo2();
    mi("before_free");

    xfree(S);
    struct mallinfo2 m1 = mallinfo2();
    mi("after_free_small");
    printf("CHK small_held_by_tcache=%d\n",
           m1.uordblks == m0.uordblks && m1.fordblks == m0.fordblks
                   && m1.ordblks == m0.ordblks
               ? 1
               : 0);

    xfree(L);
    uintptr_t hu = f_fd(L);
    struct mallinfo2 m2 = mallinfo2();
    mi("after_free_large");
    links("unsorted_L", L);
    printf("CHK large_bypasses_tcache=%d\n",
           f_fd(L) == hu && f_bk(L) == hu && m2.uordblks + 1600 == m1.uordblks
                   && m2.ordblks == m1.ordblks + 1
               ? 1
               : 0);
    uintptr_t off = 0, base = 0;
    int inl = addr_in_libc(hu, &off, &base);
    printf("LIBC libc_base=%p unsorted_head=%p off=0x%llx\n",
           P(base), P(hu), (unsigned long long)off);
    printf("CHK unsorted_head_in_libc=%d\n", inl);

    struct mallinfo2 m3 = mallinfo2();
    uintptr_t rS = xmalloc(200);
    struct mallinfo2 m4 = mallinfo2();
    printf("GET  r_small_tcache p=%p expect_S=%p match=%d\n", P(rS), P(S),
           rS == S ? 1 : 0);
    printf("CHK tcache_take=%d\n",
           rS == S && m4.uordblks == m3.uordblks && m4.ordblks == m3.ordblks ? 1 : 0);
    uintptr_t rL = xmalloc(1584);
    printf("GET  r_large_unsorted p=%p expect_L=%p match=%d\n", P(rL), P(L),
           rL == L ? 1 : 0);
    printf("CHK unsorted_exact_large=%d\n", rL == L ? 1 : 0);
    mi("after_gets");
}

int main(int argc, char **argv)
{
    if (argc != 2) {
        fprintf(stderr,
                "usage: %s <unsorted_insert|exact_hit|archive_flow|"
                "last_remainder|tcache_gate>\n",
                argv[0]);
        return 2;
    }
    const char *c = argv[1];
    if (strcmp(c, "unsorted_insert") == 0)
        case_unsorted_insert();
    else if (strcmp(c, "exact_hit") == 0)
        case_exact_hit();
    else if (strcmp(c, "archive_flow") == 0)
        case_archive_flow();
    else if (strcmp(c, "last_remainder") == 0)
        case_last_remainder();
    else if (strcmp(c, "tcache_gate") == 0)
        case_tcache_gate();
    else {
        fprintf(stderr, "unknown case: %s\n", c);
        return 2;
    }
    return 0;
}
