#include "int_array.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static int tests_run;
static int tests_failed;
static int assertions;
static int failures;

static int check_int(long long actual, long long expected,
                     const char *actual_text, const char *expected_text,
                     const char *file, int line, int fatal) {
    assertions++;
    if (actual == expected) {
        return 1;
    }

    failures++;
    printf("  FAIL %s:%d: %s\n", file, line, fatal ? "REQUIRE" : "CHECK");
    printf("    actual:   %s = %lld\n", actual_text, actual);
    printf("    expected: %s = %lld\n", expected_text, expected);
    return 0;
}

static int check_size(size_t actual, size_t expected,
                      const char *actual_text, const char *expected_text,
                      const char *file, int line) {
    assertions++;
    if (actual == expected) {
        return 1;
    }

    failures++;
    printf("  FAIL %s:%d: CHECK_SIZE\n", file, line);
    printf("    actual:   %s = %llu\n", actual_text,
           (unsigned long long)actual);
    printf("    expected: %s = %llu\n", expected_text,
           (unsigned long long)expected);
    return 0;
}

#define CHECK_INT(actual, expected)                                           \
    (void)check_int((long long)(actual), (long long)(expected), #actual,      \
                    #expected, __FILE__, __LINE__, 0)

#define CHECK_STATUS(actual, expected) CHECK_INT(actual, expected)

#define REQUIRE_STATUS(actual, expected)                                      \
    do {                                                                      \
        if (!check_int((long long)(actual), (long long)(expected), #actual,   \
                       #expected, __FILE__, __LINE__, 1)) {                   \
            return;                                                           \
        }                                                                     \
    } while (0)

#define CHECK_SIZE(actual, expected)                                          \
    (void)check_size((actual), (expected), #actual, #expected, __FILE__,       \
                     __LINE__)

#define CHECK_TRUE(condition) CHECK_INT((condition) ? 1 : 0, 1)

#define REQUIRE_TRUE(condition)                                               \
    do {                                                                      \
        if (!check_int((condition) ? 1 : 0, 1, #condition, "true", __FILE__,  \
                       __LINE__, 1)) {                                        \
            return;                                                           \
        }                                                                     \
    } while (0)

static void test_create_empty_and_free(void) {
    int_array *a = NULL;
    int value = 123456;

    REQUIRE_STATUS(da_create(0, &a), DA_OK);
    REQUIRE_TRUE(a != NULL);
    CHECK_SIZE(da_size(a), 0);
    CHECK_SIZE(da_capacity(a), 0);
    CHECK_STATUS(da_get(a, 0, &value), DA_ERR_INDEX);
    CHECK_INT(value, 123456);
    CHECK_STATUS(da_pop(a, &value), DA_ERR_EMPTY);
    CHECK_INT(value, 123456);
    CHECK_STATUS(da_set(a, 0, 9), DA_ERR_INDEX);

    da_free(&a);
    CHECK_TRUE(a == NULL);
    da_free(&a);
    da_free(NULL);
}

static void test_create_with_reserve(void) {
    int_array *a = NULL;
    int value = 0;

    REQUIRE_STATUS(da_create(8, &a), DA_OK);
    REQUIRE_TRUE(a != NULL);
    CHECK_SIZE(da_size(a), 0);
    CHECK_SIZE(da_capacity(a), 8);

    for (int i = 0; i < 8; ++i) {
        CHECK_STATUS(da_push(a, (i + 1) * 10), DA_OK);
    }
    CHECK_SIZE(da_size(a), 8);
    CHECK_SIZE(da_capacity(a), 8);
    CHECK_STATUS(da_get(a, 7, &value), DA_OK);
    CHECK_INT(value, 80);
    CHECK_STATUS(da_push(a, 90), DA_OK);
    CHECK_SIZE(da_capacity(a), 16);

    da_free(&a);
}

static void test_first_allocation_and_growth(void) {
    int_array *a = NULL;
    int value = 0;

    REQUIRE_STATUS(da_create(0, &a), DA_OK);
    REQUIRE_TRUE(a != NULL);

    CHECK_STATUS(da_push(a, 1), DA_OK);
    CHECK_SIZE(da_size(a), 1);
    CHECK_SIZE(da_capacity(a), 4);

    for (int i = 2; i <= 5; ++i) {
        CHECK_STATUS(da_push(a, i), DA_OK);
    }
    CHECK_SIZE(da_size(a), 5);
    CHECK_SIZE(da_capacity(a), 8);

    for (int i = 6; i <= 9; ++i) {
        CHECK_STATUS(da_push(a, i), DA_OK);
    }
    CHECK_SIZE(da_size(a), 9);
    CHECK_SIZE(da_capacity(a), 16);

    for (int i = 10; i <= 17; ++i) {
        CHECK_STATUS(da_push(a, i), DA_OK);
    }
    CHECK_SIZE(da_size(a), 17);
    CHECK_SIZE(da_capacity(a), 32);

    for (int i = 1; i <= 17; ++i) {
        CHECK_STATUS(da_get(a, (size_t)i - 1, &value), DA_OK);
        CHECK_INT(value, i);
    }

    da_free(&a);
}

static void test_full_capacity_preserves_values(void) {
    int_array *a = NULL;
    int value = 0;

    REQUIRE_STATUS(da_create(2, &a), DA_OK);
    REQUIRE_TRUE(a != NULL);
    CHECK_STATUS(da_push(a, 11), DA_OK);
    CHECK_STATUS(da_push(a, 22), DA_OK);
    CHECK_SIZE(da_size(a), 2);
    CHECK_SIZE(da_capacity(a), 2);
    CHECK_STATUS(da_set(a, 1, 220), DA_OK);
    CHECK_STATUS(da_get(a, 1, &value), DA_OK);
    CHECK_INT(value, 220);

    CHECK_STATUS(da_push(a, 33), DA_OK);
    CHECK_SIZE(da_size(a), 3);
    CHECK_SIZE(da_capacity(a), 4);
    CHECK_STATUS(da_get(a, 0, &value), DA_OK);
    CHECK_INT(value, 11);
    CHECK_STATUS(da_get(a, 1, &value), DA_OK);
    CHECK_INT(value, 220);
    CHECK_STATUS(da_get(a, 2, &value), DA_OK);
    CHECK_INT(value, 33);

    da_free(&a);
}

static void test_get_set_and_invalid_indices(void) {
    int_array *a = NULL;
    int value = -777;

    REQUIRE_STATUS(da_create(0, &a), DA_OK);
    REQUIRE_TRUE(a != NULL);
    CHECK_STATUS(da_push(a, 10), DA_OK);
    CHECK_STATUS(da_push(a, 20), DA_OK);

    CHECK_STATUS(da_get(a, 2, &value), DA_ERR_INDEX);
    CHECK_INT(value, -777);
    CHECK_STATUS(da_get(a, (size_t)-1, &value), DA_ERR_INDEX);
    CHECK_INT(value, -777);
    CHECK_STATUS(da_set(a, 2, 30), DA_ERR_INDEX);
    CHECK_STATUS(da_set(a, (size_t)-1, 30), DA_ERR_INDEX);
    CHECK_SIZE(da_size(a), 2);

    CHECK_STATUS(da_set(a, 0, 11), DA_OK);
    CHECK_STATUS(da_get(a, 0, &value), DA_OK);
    CHECK_INT(value, 11);
    CHECK_STATUS(da_get(a, 1, &value), DA_OK);
    CHECK_INT(value, 20);
    CHECK_SIZE(da_size(a), 2);

    da_free(&a);
}

static void test_pop_order_and_empty(void) {
    int_array *a = NULL;
    int value = -444;

    REQUIRE_STATUS(da_create(0, &a), DA_OK);
    REQUIRE_TRUE(a != NULL);
    CHECK_STATUS(da_push(a, 10), DA_OK);
    CHECK_STATUS(da_push(a, 20), DA_OK);
    CHECK_STATUS(da_push(a, 30), DA_OK);

    CHECK_STATUS(da_pop(a, &value), DA_OK);
    CHECK_INT(value, 30);
    CHECK_SIZE(da_size(a), 2);
    CHECK_SIZE(da_capacity(a), 4);
    CHECK_STATUS(da_pop(a, &value), DA_OK);
    CHECK_INT(value, 20);
    CHECK_STATUS(da_pop(a, &value), DA_OK);
    CHECK_INT(value, 10);
    CHECK_SIZE(da_size(a), 0);
    CHECK_SIZE(da_capacity(a), 4);

    value = -444;
    CHECK_STATUS(da_pop(a, &value), DA_ERR_EMPTY);
    CHECK_INT(value, -444);
    CHECK_SIZE(da_size(a), 0);
    CHECK_STATUS(da_get(a, 0, &value), DA_ERR_INDEX);

    da_free(&a);
}

static void test_pop_then_reuse(void) {
    int_array *a = NULL;
    int value = 0;

    REQUIRE_STATUS(da_create(0, &a), DA_OK);
    REQUIRE_TRUE(a != NULL);
    CHECK_STATUS(da_push(a, 1), DA_OK);
    CHECK_STATUS(da_push(a, 2), DA_OK);
    CHECK_STATUS(da_push(a, 3), DA_OK);
    CHECK_STATUS(da_pop(a, &value), DA_OK);
    CHECK_STATUS(da_pop(a, &value), DA_OK);
    CHECK_SIZE(da_size(a), 1);

    /* 容量仍为 4，但下标 1、2 的旧值不能通过 get 读取。 */
    CHECK_STATUS(da_get(a, 1, &value), DA_ERR_INDEX);
    CHECK_STATUS(da_push(a, 20), DA_OK);
    CHECK_STATUS(da_push(a, 30), DA_OK);
    CHECK_SIZE(da_size(a), 3);

    CHECK_STATUS(da_get(a, 0, &value), DA_OK);
    CHECK_INT(value, 1);
    CHECK_STATUS(da_get(a, 1, &value), DA_OK);
    CHECK_INT(value, 20);
    CHECK_STATUS(da_get(a, 2, &value), DA_OK);
    CHECK_INT(value, 30);
    CHECK_STATUS(da_pop(a, &value), DA_OK);
    CHECK_INT(value, 30);

    da_free(&a);
}

static void test_duplicate_values(void) {
    int_array *a = NULL;
    int value = 0;

    REQUIRE_STATUS(da_create(0, &a), DA_OK);
    REQUIRE_TRUE(a != NULL);
    for (int i = 0; i < 5; ++i) {
        CHECK_STATUS(da_push(a, 7), DA_OK);
    }
    CHECK_SIZE(da_size(a), 5);
    CHECK_SIZE(da_capacity(a), 8);

    for (int i = 0; i < 5; ++i) {
        CHECK_STATUS(da_pop(a, &value), DA_OK);
        CHECK_INT(value, 7);
    }
    CHECK_SIZE(da_size(a), 0);
    CHECK_STATUS(da_pop(a, &value), DA_ERR_EMPTY);

    da_free(&a);
}

static void test_null_arguments(void) {
    int_array *a = NULL;
    int value = 321;

    CHECK_STATUS(da_create(0, NULL), DA_ERR_NULL);
    CHECK_STATUS(da_push(NULL, 1), DA_ERR_NULL);
    CHECK_STATUS(da_get(NULL, 0, &value), DA_ERR_NULL);
    CHECK_STATUS(da_get(NULL, 0, NULL), DA_ERR_NULL);
    CHECK_STATUS(da_set(NULL, 0, 1), DA_ERR_NULL);
    CHECK_STATUS(da_pop(NULL, &value), DA_ERR_NULL);
    CHECK_STATUS(da_pop(NULL, NULL), DA_ERR_NULL);
    da_free(NULL);

    REQUIRE_STATUS(da_create(0, &a), DA_OK);
    REQUIRE_TRUE(a != NULL);
    CHECK_STATUS(da_push(a, 1), DA_OK);
    CHECK_STATUS(da_get(a, 0, NULL), DA_ERR_NULL);
    CHECK_STATUS(da_pop(a, NULL), DA_ERR_NULL);
    CHECK_SIZE(da_size(a), 1);
    CHECK_STATUS(da_get(a, 0, &value), DA_OK);
    CHECK_INT(value, 1);

    da_free(&a);
}

static void test_create_overflow(void) {
    int_array *a = (int_array *)0x1;

    CHECK_STATUS(da_create(SIZE_MAX, &a), DA_ERR_OVERFLOW);
    CHECK_TRUE(a == NULL);
    CHECK_STATUS(da_create(SIZE_MAX / sizeof(int) + 1, &a),
                 DA_ERR_OVERFLOW);
    CHECK_TRUE(a == NULL);
}

static void test_large_sequence(void) {
    const int count = 1000;
    int_array *a = NULL;
    int value = 0;

    REQUIRE_STATUS(da_create(0, &a), DA_OK);
    REQUIRE_TRUE(a != NULL);

    for (int i = 0; i < count; ++i) {
        CHECK_STATUS(da_push(a, i * 3 - 500), DA_OK);
    }
    CHECK_SIZE(da_size(a), (size_t)count);
    CHECK_SIZE(da_capacity(a), 1024);

    for (int i = 0; i < count; ++i) {
        CHECK_STATUS(da_get(a, (size_t)i, &value), DA_OK);
        CHECK_INT(value, i * 3 - 500);
    }

    for (int i = count - 1; i >= 0; --i) {
        CHECK_STATUS(da_pop(a, &value), DA_OK);
        CHECK_INT(value, i * 3 - 500);
    }
    CHECK_SIZE(da_size(a), 0);
    CHECK_SIZE(da_capacity(a), 1024);

    da_free(&a);
}

static void test_free_clears_handle(void) {
    int_array *a = NULL;

    REQUIRE_STATUS(da_create(4, &a), DA_OK);
    REQUIRE_TRUE(a != NULL);
    CHECK_STATUS(da_push(a, 99), DA_OK);
    da_free(&a);
    CHECK_TRUE(a == NULL);

    /* 只对已经置空的句柄做清理，不解引用已释放对象。 */
    da_free(&a);
    CHECK_TRUE(a == NULL);
}

typedef struct test_case {
    const char *name;
    void (*function)(void);
} test_case;

int main(void) {
    static const test_case cases[] = {
        {"create_empty_and_free", test_create_empty_and_free},
        {"create_with_reserve", test_create_with_reserve},
        {"first_allocation_and_growth", test_first_allocation_and_growth},
        {"full_capacity_preserves_values", test_full_capacity_preserves_values},
        {"get_set_and_invalid_indices", test_get_set_and_invalid_indices},
        {"pop_order_and_empty", test_pop_order_and_empty},
        {"pop_then_reuse", test_pop_then_reuse},
        {"duplicate_values", test_duplicate_values},
        {"null_arguments", test_null_arguments},
        {"create_overflow", test_create_overflow},
        {"large_sequence", test_large_sequence},
        {"free_clears_handle", test_free_clears_handle}
    };
    const int case_count = (int)(sizeof(cases) / sizeof(cases[0]));

    for (int i = 0; i < case_count; ++i) {
        int assertions_before = assertions;
        int failures_before = failures;

        tests_run++;
        cases[i].function();
        if (failures != failures_before) {
            tests_failed++;
        }

        printf("%s %s assertions=%d failures=%d\n",
               failures == failures_before ? "PASS" : "FAIL",
               cases[i].name, assertions - assertions_before,
               failures - failures_before);
    }

    printf("TEST_SUMMARY tests=%d passed=%d failed=%d assertions=%d failures=%d\n",
           tests_run, tests_run - tests_failed, tests_failed, assertions,
           failures);
    printf("RESULT=%s\n", failures == 0 ? "PASSED" : "FAILED");
    return failures == 0 ? EXIT_SUCCESS : EXIT_FAILURE;
}
