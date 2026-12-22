#define _GNU_SOURCE 1
#include <gnu/libc-version.h>
#include <inttypes.h>
#include <malloc.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

/* glibc 2.39 x86_64 model used by this probe. */
#define SIZE_SZ 8u
#define CHUNK_HDR_SZ (2u * SIZE_SZ)
#define MALLOC_ALIGNMENT 16u
#define PREV_INUSE 1u
#define IS_MMAPPED 2u
#define NON_MAIN_ARENA 4u

static int checks = 0;
static int failed = 0;

#define CHECK(cond, fmt, ...)                                                  \
    do {                                                                       \
        checks++;                                                              \
        if (!(cond)) {                                                         \
            failed++;                                                          \
            printf("FAIL " fmt "\n", ##__VA_ARGS__);                           \
        }                                                                      \
    } while (0)

__attribute__((noinline, optimize("O0")))
static uint64_t load_u64(const void *addr)
{
    /* Aligned volatile load: x86_64 glibc keeps both header fields at 8 B alignment. */
    const volatile uint64_t *word = (const volatile uint64_t *)addr;
    return *word;
}

static void print_hex16(const char *tag, size_t req, const void *p)
{
    const unsigned char *bytes = (const unsigned char *)p - CHUNK_HDR_SZ;
    printf("HEX %s req=%zu p-16:", tag, req);
    for (unsigned i = 0; i < CHUNK_HDR_SZ; i++) {
        printf(" %02x", bytes[i]);
    }
    putchar('\n');
}

static void report(const char *tag, size_t req, const void *p, int expect_p)
{
    const unsigned char *raw = (const unsigned char *)p;
    uint64_t prev = load_u64(raw - CHUNK_HDR_SZ);
    uint64_t size_field = load_u64(raw - SIZE_SZ);
    uint64_t chunk_size = size_field & ~(uint64_t)(PREV_INUSE | IS_MMAPPED | NON_MAIN_ARENA);
    size_t usable = malloc_usable_size((void *)p);
    int p_bit = (int)(size_field & PREV_INUSE);
    int m_bit = (int)((size_field & IS_MMAPPED) ? 1 : 0);
    int a_bit = (int)((size_field & NON_MAIN_ARENA) ? 1 : 0);
    uint64_t model_usable = chunk_size >= SIZE_SZ ? chunk_size - SIZE_SZ : 0;
    int ok = (p_bit == expect_p && m_bit == 0 && a_bit == 0 &&
              model_usable == (uint64_t)usable);

    printf("ROW %s req=%zu p=%p usable=%zu prev=0x%" PRIx64
           " size=0x%" PRIx64 " cs=%" PRIu64
           " P%d M%d A%d model=%" PRIu64 " ok=%d\n",
           tag, req, p, usable, prev, size_field, chunk_size,
           p_bit, m_bit, a_bit, model_usable, ok);
    CHECK(ok, "row tag=%s req=%zu", tag, req);
}

int main(void)
{
    printf("MODEL glibc_runtime=%s SIZE_SZ=%u CHUNK_HDR_SZ=%u ALIGN=%u ENDIAN=little\n",
           gnu_get_libc_version(), SIZE_SZ, CHUNK_HDR_SZ, MALLOC_ALIGNMENT);
    printf("FLAG P=PREV_INUSE bit0 M=IS_MMAPPED bit1 A=NON_MAIN_ARENA bit2\n");
    printf("FIELD struct malloc_chunk: p-16=prev_size p-8=size p+0=user_data\n");

    const size_t sizes[] = {1, 8, 24, 25, 64, 100, 1024, 2048};
    void *allocated[sizeof(sizes) / sizeof(sizes[0])];

    printf("CASE allocation_sizes\n");
    for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
        allocated[i] = malloc(sizes[i]);
        if (!allocated[i]) {
            fprintf(stderr, "malloc failed at req=%zu\n", sizes[i]);
            return 2;
        }
    }
    for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
        print_hex16("scan", sizes[i], allocated[i]);
        report("scan", sizes[i], allocated[i], 1);
    }

    printf("CASE previous_chunk_user_reuse\n");
    void *prev = malloc(104);
    void *next = malloc(104);
    if (!prev || !next) {
        fprintf(stderr, "malloc failed in reuse case\n");
        return 2;
    }
    printf("SET prev[96..103]=0xa5 inside requested 104 B\n");
    volatile unsigned char *tail = (volatile unsigned char *)prev + 96;
    for (unsigned i = 0; i < 8; i++) {
        tail[i] = 0xa5;
    }

    uintptr_t prev_header = (uintptr_t)prev - CHUNK_HDR_SZ;
    uintptr_t next_header = (uintptr_t)next - CHUNK_HDR_SZ;
    uint64_t next_size_field = load_u64((unsigned char *)next - SIZE_SZ);
    uint64_t next_chunk_size = next_size_field & ~(uint64_t)7;
    uintptr_t delta = next_header - prev_header;
    uint64_t reused_prev = load_u64((unsigned char *)next - CHUNK_HDR_SZ);
    int adjacent = (delta == (uintptr_t)next_chunk_size);
    printf("CHK reuse adjacent=%d delta=%" PRIuPTR " chunk=%" PRIu64 " prev=0x%" PRIx64 "\n",
           adjacent, delta, next_chunk_size, reused_prev);
    CHECK(adjacent, "reuse adjacency");
    const uint64_t expected_prev = UINT64_C(0xa5a5a5a5a5a5a5a5);
    CHECK(reused_prev == expected_prev, "reuse prev_size pattern");
    print_hex16("reuse", 104, next);
    report("reuse", 104, next, 1);

    printf("CASE previous_chunk_free\n");
    void *guard = malloc(64);
    void *big1 = malloc(2048);
    void *big2 = malloc(2048);
    if (!guard || !big1 || !big2) {
        fprintf(stderr, "malloc failed in free-prev case\n");
        return 2;
    }
    uint64_t big1_size_field = load_u64((unsigned char *)big1 - SIZE_SZ);
    uint64_t big1_chunk_size = big1_size_field & ~(uint64_t)7;
    uintptr_t big1_header = (uintptr_t)big1 - CHUNK_HDR_SZ;
    uintptr_t big2_header = (uintptr_t)big2 - CHUNK_HDR_SZ;
    uintptr_t big_delta = big2_header - big1_header;
    int big_adjacent = (big_delta == (uintptr_t)big1_chunk_size);
    printf("PRE free(big1) req=2048 chunk=%" PRIu64 " adjacent=%d\n",
           big1_chunk_size, big_adjacent);
    CHECK(big_adjacent, "free-prev adjacency");

    free(big1);
    big1 = NULL;
    uint64_t big2_prev = load_u64((unsigned char *)big2 - CHUNK_HDR_SZ);
    printf("CHK prev_free prev=0x%" PRIx64 " expected=0x%" PRIx64 " match=%d\n",
           big2_prev, big1_chunk_size, big2_prev == big1_chunk_size);
    CHECK(big2_prev == big1_chunk_size, "freed chunk size in prev_size");
    print_hex16("prev_free", 2048, big2);
    report("prev_free", 2048, big2, 0);

    for (size_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
        free(allocated[i]);
    }
    free(prev);
    free(next);
    free(guard);
    free(big2);

    printf("DONE checks=%d failed=%d\n", checks, failed);
    return failed ? 1 : 0;
}
