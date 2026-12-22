#ifndef TEST_HARNESS_H
#define TEST_HARNESS_H

#include <stddef.h>

typedef void (*test_function)(void);

typedef struct {
    const char *name;
    test_function function;
} test_case;

int test_run_all(const test_case *cases, size_t count);

/* 返回 1 表示断言通过，0 表示失败。 */
int test_check_int(long long actual, long long expected,
                   const char *actual_expression,
                   const char *expected_expression,
                   const char *file, int line, int fatal);

#define CHECK_INT(actual, expected)                                      \
    do {                                                                \
        (void)test_check_int((long long)(actual),                       \
                             (long long)(expected),                     \
                             #actual, #expected,                        \
                             __FILE__, __LINE__, 0);                    \
    } while (0)

#define REQUIRE_INT(actual, expected)                                   \
    do {                                                                \
        if (!test_check_int((long long)(actual),                        \
                            (long long)(expected),                      \
                            #actual, #expected,                         \
                            __FILE__, __LINE__, 1)) {                   \
            return;                                                     \
        }                                                               \
    } while (0)

#define CHECK_STATUS(actual, expected) CHECK_INT(actual, expected)
#define REQUIRE_STATUS(actual, expected) REQUIRE_INT(actual, expected)

#endif
