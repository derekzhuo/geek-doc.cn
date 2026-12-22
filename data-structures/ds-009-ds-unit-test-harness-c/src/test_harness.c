#include "test_harness.h"

#include <stdio.h>
#include <string.h>

typedef struct {
    const char *current_test;
    int tests_run;
    int tests_passed;
    int tests_failed;
    int test_assertions;
    int test_failures;
    int fatal_stopped;
    int assertions;
    int failures;
} test_harness_state;

static test_harness_state state;

static void print_operand(const char *label, const char *expression,
                          long long value)
{
    char numeric[32];
    int padding = 9 - (int)strlen(label);

    snprintf(numeric, sizeof(numeric), "%lld", value);
    printf("    %s:%*s", label, padding, "");
    if (strcmp(expression, numeric) == 0) {
        printf("%s\n", expression);
    } else {
        printf("%s = %lld\n", expression, value);
    }
}

int test_check_int(long long actual, long long expected,
                   const char *actual_expression,
                   const char *expected_expression,
                   const char *file, int line, int fatal)
{
    state.assertions++;
    state.test_assertions++;

    if (actual == expected) {
        return 1;
    }

    state.failures++;
    state.test_failures++;

    if (state.test_failures == 1) {
        printf("FAIL %s\n", state.current_test);
    }
    printf("  %s:%d: %s\n", file, line,
           fatal ? "REQUIRE_INT (fatal)" : "CHECK_INT");
    print_operand("actual", actual_expression, actual);
    print_operand("expected", expected_expression, expected);

    if (fatal) {
        state.fatal_stopped = 1;
    }
    return 0;
}

int test_run_all(const test_case *cases, size_t count)
{
    size_t i;

    setvbuf(stdout, NULL, _IOLBF, 0);

    for (i = 0; i < count; ++i) {
        state.current_test = cases[i].name;
        state.test_assertions = 0;
        state.test_failures = 0;
        state.fatal_stopped = 0;

        cases[i].function();
        state.tests_run++;

        if (state.test_failures == 0) {
            state.tests_passed++;
            printf("PASS %s assertions=%d\n",
                   cases[i].name, state.test_assertions);
        } else {
            state.tests_failed++;
            printf("  END %s assertions=%d failures=%d%s\n",
                   cases[i].name, state.test_assertions,
                   state.test_failures,
                   state.fatal_stopped ? " stopped_by_fatal" : "");
        }
    }

    printf("TEST_SUMMARY tests=%d passed=%d failed=%d "
           "assertions=%d failures=%d\n",
           state.tests_run, state.tests_passed, state.tests_failed,
           state.assertions, state.failures);

    if (state.tests_failed != 0) {
        printf("RESULT=FAILED\n");
        return 1;
    }

    printf("RESULT=PASSED\n");
    return 0;
}
