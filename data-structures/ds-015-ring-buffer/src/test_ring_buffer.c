#define _POSIX_C_SOURCE 200809L
#include "ring_buffer.h"

#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static int g_tests = 0;
static int g_passed = 0;
static int g_failed = 0;
static long g_asserts = 0;
static long g_failures = 0;

static const char *g_test_name = "";
static long g_test_asserts0 = 0;
static long g_test_failures0 = 0;

static void check_impl(int cond, const char *expr, const char *file, int line) {
    g_asserts++;
    if (!cond) {
        g_failures++;
        printf("  FAIL %s:%d %s\n", file, line, expr);
    }
}

#define CHECK(cond) check_impl((cond) ? 1 : 0, #cond, __FILE__, __LINE__)

static void test_begin(const char *name) {
    g_tests++;
    g_test_name = name;
    g_test_asserts0 = g_asserts;
    g_test_failures0 = g_failures;
}

static void test_end(void) {
    long a = g_asserts - g_test_asserts0;
    long f = g_failures - g_test_failures0;
    if (f == 0) {
        g_passed++;
    } else {
        g_failed++;
    }
    printf("[%s] %s assertions=%ld failures=%ld\n",
           f == 0 ? "PASS" : "FAIL", g_test_name, a, f);
}

/* 1. 构造参数校验与 2 的幂限制 */
static void test_init_validation(void) {
    rb_count rc;
    rb_slot rs;
    uint32_t out = 0;

    test_begin("init_validation");
    CHECK(rbc_init(NULL, 8) == RB_ERR_NULL);
    CHECK(rbc_init(&rc, 0) == RB_ERR_INVALID);
    CHECK(rbc_init(&rc, 6) == RB_ERR_INVALID);
    CHECK(rbc_init(&rc, 12) == RB_ERR_INVALID);
    CHECK(rbc_init(&rc, (size_t)1 << 62) == RB_ERR_INVALID);
    CHECK(rbc_init(&rc, 1) == RB_OK);
    CHECK(rbc_capacity(&rc) == 1);
    CHECK(rbc_empty(&rc) == 1 && rbc_full(&rc) == 0 && rbc_size(&rc) == 0);
    CHECK(rbc_push(&rc, 7, RB_REJECT) == RB_OK);
    CHECK(rbc_full(&rc) == 1 && rbc_size(&rc) == 1);
    CHECK(rbc_push(&rc, 8, RB_REJECT) == RB_ERR_FULL);
    CHECK(rbc_pop(&rc, &out) == RB_OK && out == 7);
    rbc_free(&rc);
    CHECK(rc.buf == NULL && rbc_capacity(&rc) == 0 && rbc_size(&rc) == 0);

    CHECK(rbs_init(NULL, 4) == RB_ERR_NULL);
    CHECK(rbs_init(&rs, 1) == RB_ERR_INVALID);
    CHECK(rbs_init(&rs, 3) == RB_ERR_INVALID);
    CHECK(rbs_init(&rs, 4) == RB_OK);
    CHECK(rbs_capacity(&rs) == 4);
    CHECK(rbs_usable(&rs) == 3);
    CHECK(rbs_empty(&rs) == 1 && rbs_full(&rs) == 0 && rbs_size(&rs) == 0);
    rbs_free(&rs);
    CHECK(rs.buf == NULL && rbs_capacity(&rs) == 0);

    rbc_free(NULL);
    rbs_free(NULL);
    test_end();
}

/* 2. 计数法：空环、FIFO 顺序、空弹出不写 out */
static void test_count_empty_fifo(void) {
    rb_count rb;
    uint32_t v = 0xDEADBEEFu;

    test_begin("count_empty_fifo");
    CHECK(rbc_init(&rb, 8) == RB_OK);
    CHECK(rbc_empty(&rb) == 1 && rbc_full(&rb) == 0 && rbc_size(&rb) == 0);
    CHECK(rbc_pop(&rb, &v) == RB_ERR_EMPTY);
    CHECK(v == 0xDEADBEEFu);
    CHECK(rbc_push(&rb, 1, RB_REJECT) == RB_OK);
    CHECK(rbc_push(&rb, 2, RB_REJECT) == RB_OK);
    CHECK(rbc_push(&rb, 3, RB_REJECT) == RB_OK);
    CHECK(rbc_size(&rb) == 3 && rbc_empty(&rb) == 0);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 1);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 2);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 3);
    CHECK(rbc_empty(&rb) == 1);
    CHECK(rbc_pop(&rb, &v) == RB_ERR_EMPTY);
    rbc_free(&rb);
    test_end();
}

/* 3. 计数法：满拒绝（count == capacity 判满） */
static void test_count_full_reject(void) {
    rb_count rb;
    uint32_t v = 0;

    test_begin("count_full_reject");
    CHECK(rbc_init(&rb, 4) == RB_OK);
    for (uint32_t i = 0; i < 4; i++) {
        CHECK(rbc_push(&rb, 10 + i * 10, RB_REJECT) == RB_OK);
    }
    CHECK(rbc_full(&rb) == 1 && rbc_size(&rb) == 4);
    CHECK(rbc_push(&rb, 50, RB_REJECT) == RB_ERR_FULL);
    CHECK(rbc_size(&rb) == 4);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 10);
    CHECK(rbc_push(&rb, 50, RB_REJECT) == RB_OK);
    CHECK(rbc_size(&rb) == 4 && rbc_full(&rb) == 1);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 20);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 30);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 40);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 50);
    CHECK(rbc_empty(&rb) == 1);
    rbc_free(&rb);
    test_end();
}

/* 4. 计数法：tail/head 越过数组末尾的绕回边界 */
static void test_count_wrap_boundary(void) {
    rb_count rb;
    uint32_t v = 0;

    test_begin("count_wrap_boundary");
    CHECK(rbc_init(&rb, 8) == RB_OK);
    for (uint32_t i = 0; i < 5; i++) {
        CHECK(rbc_push(&rb, i, RB_REJECT) == RB_OK);
    }
    for (uint32_t i = 0; i < 5; i++) {
        CHECK(rbc_pop(&rb, &v) == RB_OK && v == i);
    }
    CHECK(rb.head == 5 && rb.tail == 5 && rbc_empty(&rb) == 1);
    for (uint32_t i = 0; i < 7; i++) {
        CHECK(rbc_push(&rb, 100 + i, RB_REJECT) == RB_OK);
    }
    CHECK(rb.tail == 4 && rb.head == 5);
    CHECK(rb.tail < rb.head);
    for (uint32_t i = 0; i < 7; i++) {
        CHECK(rbc_pop(&rb, &v) == RB_OK && v == 100 + i);
    }
    CHECK(rb.head == 4 && rb.tail == 4 && rbc_empty(&rb) == 1);
    for (uint32_t i = 0; i < 6; i++) {
        CHECK(rbc_push(&rb, 200 + i, RB_REJECT) == RB_OK);
    }
    CHECK(rb.tail == 2 && rb.head == 4);
    for (uint32_t i = 0; i < 6; i++) {
        CHECK(rbc_pop(&rb, &v) == RB_OK && v == 200 + i);
    }
    CHECK(rb.head == 2 && rb.tail == 2 && rbc_empty(&rb) == 1);
    rbc_free(&rb);
    test_end();
}

/* 5. 计数法：满时覆盖最旧元素 */
static void test_count_overwrite(void) {
    rb_count rb;
    uint32_t v = 0;

    test_begin("count_overwrite");
    CHECK(rbc_init(&rb, 4) == RB_OK);
    for (uint32_t i = 1; i <= 4; i++) {
        CHECK(rbc_push(&rb, i, RB_REJECT) == RB_OK);
    }
    CHECK(rbc_full(&rb) == 1);
    CHECK(rbc_push(&rb, 5, RB_OVERWRITE) == RB_OK);
    CHECK(rbc_push(&rb, 6, RB_OVERWRITE) == RB_OK);
    CHECK(rbc_size(&rb) == 4 && rbc_full(&rb) == 1);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 3);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 4);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 5);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 6);
    CHECK(rbc_empty(&rb) == 1);
    for (uint32_t i = 7; i <= 10; i++) {
        CHECK(rbc_push(&rb, i, RB_OVERWRITE) == RB_OK);
    }
    CHECK(rbc_push(&rb, 11, RB_OVERWRITE) == RB_OK);
    CHECK(rbc_push(&rb, 12, RB_OVERWRITE) == RB_OK);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 9);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 10);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 11);
    CHECK(rbc_pop(&rb, &v) == RB_OK && v == 12);
    CHECK(rbc_empty(&rb) == 1);
    rbc_free(&rb);
    test_end();
}

/* 6. 留空法：容量 4 只能放 3 个元素，空一格判满 */
static void test_slot_empty_full(void) {
    rb_slot rs;
    uint32_t v = 0;

    test_begin("slot_empty_full");
    CHECK(rbs_init(&rs, 4) == RB_OK);
    CHECK(rbs_usable(&rs) == 3);
    CHECK(rbs_empty(&rs) == 1 && rbs_full(&rs) == 0 && rbs_size(&rs) == 0);
    CHECK(rbs_pop(&rs, &v) == RB_ERR_EMPTY);
    for (uint32_t i = 1; i <= 3; i++) {
        CHECK(rbs_push(&rs, i, RB_REJECT) == RB_OK);
    }
    CHECK(rbs_size(&rs) == 3 && rbs_full(&rs) == 1);
    CHECK(rbs_push(&rs, 4, RB_REJECT) == RB_ERR_FULL);
    CHECK(rbs_size(&rs) == 3);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 1);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 2);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 3);
    CHECK(rbs_empty(&rs) == 1 && rbs_size(&rs) == 0);
    CHECK(rbs_pop(&rs, &v) == RB_ERR_EMPTY);
    rbs_free(&rs);
    test_end();
}

/* 7. 留空法：head / tail 都跨过数组末尾后的顺序 */
static void test_slot_wrap_boundary(void) {
    rb_slot rs;
    uint32_t v = 0;

    test_begin("slot_wrap_boundary");
    CHECK(rbs_init(&rs, 4) == RB_OK);
    CHECK(rbs_push(&rs, 10, RB_REJECT) == RB_OK);
    CHECK(rbs_push(&rs, 11, RB_REJECT) == RB_OK);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 10);
    CHECK(rbs_push(&rs, 12, RB_REJECT) == RB_OK);
    CHECK(rbs_push(&rs, 13, RB_REJECT) == RB_OK);
    CHECK(rbs_full(&rs) == 1);
    CHECK(rbs_size(&rs) == 3);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 11);
    CHECK(rbs_push(&rs, 14, RB_REJECT) == RB_OK);
    CHECK(rbs_full(&rs) == 1);
    CHECK(rs.tail == 1 && rs.head == 2);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 12);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 13);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 14);
    CHECK(rs.head == 1 && rs.tail == 1 && rbs_empty(&rs) == 1);
    rbs_free(&rs);
    test_end();
}

/* 8. 留空法：覆盖模式挤掉最旧元素 */
static void test_slot_overwrite(void) {
    rb_slot rs;
    uint32_t v = 0;

    test_begin("slot_overwrite");
    CHECK(rbs_init(&rs, 4) == RB_OK);
    for (uint32_t i = 1; i <= 3; i++) {
        CHECK(rbs_push(&rs, i, RB_REJECT) == RB_OK);
    }
    CHECK(rbs_full(&rs) == 1);
    CHECK(rbs_push(&rs, 4, RB_OVERWRITE) == RB_OK);
    CHECK(rbs_size(&rs) == 3 && rbs_full(&rs) == 1);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 2);
    CHECK(rbs_push(&rs, 5, RB_REJECT) == RB_OK);
    CHECK(rbs_push(&rs, 6, RB_OVERWRITE) == RB_OK);
    CHECK(rbs_size(&rs) == 3 && rbs_full(&rs) == 1);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 4);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 5);
    CHECK(rbs_pop(&rs, &v) == RB_OK && v == 6);
    CHECK(rbs_empty(&rs) == 1);
    rbs_free(&rs);
    test_end();
}

/* 9. NULL 句柄与 NULL 输出指针 */
static void test_null_args(void) {
    rb_count rc;
    rb_slot rs;
    uint32_t v = 0;

    test_begin("null_args");
    CHECK(rbc_push(NULL, 1, RB_REJECT) == RB_ERR_NULL);
    CHECK(rbc_pop(NULL, &v) == RB_ERR_NULL);
    CHECK(rbc_size(NULL) == 0 && rbc_capacity(NULL) == 0);
    CHECK(rbc_empty(NULL) == 1 && rbc_full(NULL) == 0);
    CHECK(rbs_push(NULL, 1, RB_REJECT) == RB_ERR_NULL);
    CHECK(rbs_pop(NULL, &v) == RB_ERR_NULL);
    CHECK(rbs_size(NULL) == 0 && rbs_capacity(NULL) == 0 && rbs_usable(NULL) == 0);
    CHECK(rbs_empty(NULL) == 1 && rbs_full(NULL) == 0);
    CHECK(rbspsc_init(NULL, &v, 4) == RB_ERR_NULL);
    CHECK(rbspsc_init(NULL, NULL, 4) == RB_ERR_NULL);
    CHECK(rbspsc_push(NULL, 1) == RB_ERR_NULL);
    CHECK(rbspsc_pop(NULL, &v) == RB_ERR_NULL);
    CHECK(rbspsc_size(NULL) == 0);

    CHECK(rbc_init(&rc, 2) == RB_OK);
    CHECK(rbc_pop(&rc, NULL) == RB_ERR_NULL);
    rbc_free(&rc);
    CHECK(rbs_init(&rs, 4) == RB_OK);
    CHECK(rbs_pop(&rs, NULL) == RB_ERR_NULL);
    rbs_free(&rs);
    test_end();
}

/* 10. 重复值不按内容去重 */
static void test_duplicate_values(void) {
    rb_count rc;
    rb_slot rs;
    uint32_t v = 0;

    test_begin("duplicate_values");
    CHECK(rbc_init(&rc, 8) == RB_OK);
    for (int i = 0; i < 5; i++) {
        CHECK(rbc_push(&rc, 7, RB_REJECT) == RB_OK);
    }
    CHECK(rbc_size(&rc) == 5);
    for (int i = 0; i < 5; i++) {
        CHECK(rbc_pop(&rc, &v) == RB_OK && v == 7);
    }
    CHECK(rbc_empty(&rc) == 1);
    rbc_free(&rc);

    CHECK(rbs_init(&rs, 8) == RB_OK);
    for (int i = 0; i < 7; i++) {
        CHECK(rbs_push(&rs, 9, RB_REJECT) == RB_OK);
    }
    CHECK(rbs_size(&rs) == 7 && rbs_full(&rs) == 1);
    for (int i = 0; i < 7; i++) {
        CHECK(rbs_pop(&rs, &v) == RB_OK && v == 9);
    }
    CHECK(rbs_empty(&rs) == 1);
    rbs_free(&rs);
    test_end();
}

/* 11. 单线程交替读写 + 校验和，反复绕回 */
static void test_alternating_checksum(void) {
    uint64_t sum_count = 0;
    uint64_t sum_slot = 0;

    test_begin("alternating_checksum");
    {
        rb_count rc;
        uint32_t v = 0;
        CHECK(rbc_init(&rc, 16) == RB_OK);
        for (uint32_t i = 0; i < 16; i++) {
            CHECK(rbc_push(&rc, i, RB_REJECT) == RB_OK);
        }
        for (uint32_t i = 0; i < 20000; i++) {
            CHECK(rbc_pop(&rc, &v) == RB_OK);
            CHECK(v == i);
            sum_count += v;
            CHECK(rbc_push(&rc, i + 16, RB_REJECT) == RB_OK);
        }
        CHECK(rbc_size(&rc) == 16);
        rbc_free(&rc);
    }
    {
        rb_slot rs;
        uint32_t v = 0;
        CHECK(rbs_init(&rs, 16) == RB_OK);
        for (uint32_t i = 0; i < 15; i++) {
            CHECK(rbs_push(&rs, i, RB_REJECT) == RB_OK);
        }
        for (uint32_t i = 0; i < 20000; i++) {
            CHECK(rbs_pop(&rs, &v) == RB_OK);
            CHECK(v == i);
            sum_slot += v;
            CHECK(rbs_push(&rs, i + 15, RB_REJECT) == RB_OK);
        }
        CHECK(rbs_size(&rs) == 15);
        rbs_free(&rs);
    }
    CHECK(sum_count == 199990000ull);
    CHECK(sum_slot == 199990000ull);
    printf("CHECKSUM count=%llu slot=%llu expected=199990000\n",
           (unsigned long long)sum_count, (unsigned long long)sum_slot);
    test_end();
}

/* 12. 两个线程的 SPSC 压力 + 数据校验和 */
#define SPSC_CAP 1024u
#define SPSC_ITEMS 1000000u

static uint32_t g_spsc_buf[SPSC_CAP];
static rb_spsc g_spsc;
static uint32_t g_spsc_produced = 0;
static uint32_t g_spsc_consumed = 0;
static unsigned long long g_spsc_sum = 0;
static uint32_t g_spsc_xor = 0;
static unsigned long long g_spsc_mismatch = 0;

static void *spsc_producer(void *arg) {
    (void)arg;
    uint32_t produced = 0;
    for (uint32_t i = 0; i < SPSC_ITEMS; i++) {
        while (rbspsc_push(&g_spsc, i + 1) == RB_ERR_FULL) {
            /* 环满时等待消费端释放槽位 */
        }
        produced++;
    }
    g_spsc_produced = produced;
    return NULL;
}

static void *spsc_consumer(void *arg) {
    (void)arg;
    unsigned long long sum = 0;
    uint32_t x = 0;
    uint32_t consumed = 0;
    unsigned long long mismatch = 0;
    for (uint32_t i = 0; i < SPSC_ITEMS; i++) {
        uint32_t v = 0;
        while (rbspsc_pop(&g_spsc, &v) == RB_ERR_EMPTY) {
            /* 环空时等待生产端发布数据 */
        }
        if (v != i + 1) {
            mismatch++;
        }
        sum += v;
        x ^= v;
        consumed++;
    }
    g_spsc_consumed = consumed;
    g_spsc_sum = sum;
    g_spsc_xor = x;
    g_spsc_mismatch = mismatch;
    return NULL;
}

static void test_spsc_threaded(void) {
    pthread_t prod;
    pthread_t cons;
    uint32_t expected_xor = 0;

    test_begin("spsc_threaded");
    for (uint32_t i = 1; i <= SPSC_ITEMS; i++) {
        expected_xor ^= i;
    }
    CHECK(rbspsc_init(&g_spsc, g_spsc_buf, SPSC_CAP) == RB_OK);
    CHECK(rbspsc_size(&g_spsc) == 0);
    int prc = pthread_create(&prod, NULL, spsc_producer, NULL);
    int crc = pthread_create(&cons, NULL, spsc_consumer, NULL);
    CHECK(prc == 0 && crc == 0);
    if (prc == 0) {
        pthread_join(prod, NULL);
    }
    if (crc == 0) {
        pthread_join(cons, NULL);
    }
    unsigned long long expected_sum = (unsigned long long)SPSC_ITEMS * (SPSC_ITEMS + 1) / 2;
    CHECK(g_spsc_produced == SPSC_ITEMS && g_spsc_consumed == SPSC_ITEMS);
    CHECK(g_spsc_mismatch == 0);
    CHECK(g_spsc_sum == expected_sum);
    CHECK(g_spsc_xor == expected_xor);
    CHECK(rbspsc_size(&g_spsc) == 0);
    printf("SPSC items=%u cap=%u produced=%u consumed=%u sum=%llu xor=0x%08x mismatches=%llu size_after=%zu\n",
           SPSC_ITEMS, SPSC_CAP, g_spsc_produced, g_spsc_consumed,
           g_spsc_sum, g_spsc_xor, g_spsc_mismatch, rbspsc_size(&g_spsc));
    test_end();
}

/* 13. 单线程定量检查：100 万次 pop+push 配对的耗时 */
#define BENCH_CAP 1024u
#define BENCH_OPS 1000000u

static uint64_t now_ns(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ull + (uint64_t)ts.tv_nsec;
}

static void bench_modes(void) {
    unsigned long long expected_sum =
        (unsigned long long)BENCH_OPS * (BENCH_OPS - 1) / 2;

    test_begin("bench_quantitative");
    {
        rb_count rc;
        uint32_t v = 0;
        unsigned long long sum = 0;
        unsigned long long mismatches = 0;
        CHECK(rbc_init(&rc, BENCH_CAP) == RB_OK);
        for (uint32_t i = 0; i < BENCH_CAP / 2; i++) {
            CHECK(rbc_push(&rc, i, RB_REJECT) == RB_OK);
        }
        uint64_t t0 = now_ns();
        for (uint32_t i = 0; i < BENCH_OPS; i++) {
            rbc_pop(&rc, &v);
            if (v != i) {
                mismatches++;
            }
            sum += v;
            rbc_push(&rc, i + BENCH_CAP / 2, RB_REJECT);
        }
        uint64_t t1 = now_ns();
        double ns_per_pair = (double)(t1 - t0) / (double)BENCH_OPS;
        printf("BENCH mode=count cap=%u ops=%u ns_per_pair=%.2f sum=%llu mismatches=%llu\n",
               BENCH_CAP, BENCH_OPS, ns_per_pair, sum, mismatches);
        CHECK(mismatches == 0);
        CHECK(sum == expected_sum);
        rbc_free(&rc);
    }
    {
        rb_slot rs;
        uint32_t v = 0;
        unsigned long long sum = 0;
        unsigned long long mismatches = 0;
        CHECK(rbs_init(&rs, BENCH_CAP) == RB_OK);
        for (uint32_t i = 0; i < BENCH_CAP / 2; i++) {
            CHECK(rbs_push(&rs, i, RB_REJECT) == RB_OK);
        }
        uint64_t t0 = now_ns();
        for (uint32_t i = 0; i < BENCH_OPS; i++) {
            rbs_pop(&rs, &v);
            if (v != i) {
                mismatches++;
            }
            sum += v;
            rbs_push(&rs, i + BENCH_CAP / 2, RB_REJECT);
        }
        uint64_t t1 = now_ns();
        double ns_per_pair = (double)(t1 - t0) / (double)BENCH_OPS;
        printf("BENCH mode=slot cap=%u ops=%u ns_per_pair=%.2f sum=%llu mismatches=%llu\n",
               BENCH_CAP, BENCH_OPS, ns_per_pair, sum, mismatches);
        CHECK(mismatches == 0);
        CHECK(sum == expected_sum);
        rbs_free(&rs);
    }
    test_end();
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    test_init_validation();
    test_count_empty_fifo();
    test_count_full_reject();
    test_count_wrap_boundary();
    test_count_overwrite();
    test_slot_empty_full();
    test_slot_wrap_boundary();
    test_slot_overwrite();
    test_null_args();
    test_duplicate_values();
    test_alternating_checksum();
    test_spsc_threaded();
    bench_modes();
    printf("TEST_SUMMARY tests=%d passed=%d failed=%d assertions=%ld failures=%ld\n",
           g_tests, g_passed, g_failed, g_asserts, g_failures);
    if (g_failures == 0 && g_failed == 0) {
        printf("RESULT=PASSED\n");
        return 0;
    }
    printf("RESULT=FAILED\n");
    return 1;
}
