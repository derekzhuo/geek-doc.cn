#include "stack.h"
#include "test_harness.h"

static void test_init_and_empty(void)
{
    int_stack s;

    stack_init(&s);
    CHECK_INT(stack_size(&s), 0);
    CHECK_INT(stack_is_empty(&s), 1);
    CHECK_INT(stack_is_full(&s), 0);
}

static void test_empty_pop_and_top(void)
{
    int_stack s;
    int value = 1234567;

    stack_init(&s);
    CHECK_STATUS(stack_pop(&s, &value), STACK_ERR_EMPTY);
    CHECK_INT(value, 1234567);
    CHECK_STATUS(stack_top(&s, &value), STACK_ERR_EMPTY);
    CHECK_INT(value, 1234567);
    CHECK_INT(stack_size(&s), 0);
    CHECK_INT(stack_is_empty(&s), 1);
}

static void test_single_push_pop_top(void)
{
    int_stack s;
    int value = 0;

    stack_init(&s);
    REQUIRE_STATUS(stack_push(&s, 42), STACK_OK);
    CHECK_INT(stack_size(&s), 1);
    CHECK_INT(stack_is_empty(&s), 0);
    CHECK_INT(stack_is_full(&s), 0);

    CHECK_STATUS(stack_top(&s, &value), STACK_OK);
    CHECK_INT(value, 42);
    CHECK_INT(stack_size(&s), 1);

    value = 0;
    CHECK_STATUS(stack_pop(&s, &value), STACK_OK);
    CHECK_INT(value, 42);
    CHECK_INT(stack_size(&s), 0);
    CHECK_INT(stack_is_empty(&s), 1);

    CHECK_STATUS(stack_pop(&s, &value), STACK_ERR_EMPTY);
}

static void test_push_to_capacity(void)
{
    int_stack s;
    int value = 0;

    stack_init(&s);
    REQUIRE_STATUS(stack_push(&s, 10), STACK_OK);
    REQUIRE_STATUS(stack_push(&s, 20), STACK_OK);
    REQUIRE_STATUS(stack_push(&s, 30), STACK_OK);
    REQUIRE_STATUS(stack_push(&s, 40), STACK_OK);

    CHECK_INT(stack_size(&s), 4);
    CHECK_INT(stack_is_empty(&s), 0);
    CHECK_INT(stack_is_full(&s), 1);

    CHECK_STATUS(stack_top(&s, &value), STACK_OK);
    CHECK_INT(value, 40);
    CHECK_INT(stack_size(&s), 4);
}

static void test_full_push_is_atomic(void)
{
    int_stack s;
    int value = 0;
    const int expected[STACK_CAPACITY] = {40, 30, 20, 10};
    size_t i;

    stack_init(&s);
    CHECK_STATUS(stack_push(&s, 10), STACK_OK);
    CHECK_STATUS(stack_push(&s, 20), STACK_OK);
    CHECK_STATUS(stack_push(&s, 30), STACK_OK);
    CHECK_STATUS(stack_push(&s, 40), STACK_OK);

    CHECK_STATUS(stack_push(&s, 99), STACK_ERR_FULL);
    CHECK_INT(stack_size(&s), 4);
    CHECK_INT(stack_is_full(&s), 1);
    CHECK_STATUS(stack_top(&s, &value), STACK_OK);
    CHECK_INT(value, 40);

    for (i = 0; i < STACK_CAPACITY; ++i) {
        value = -1;
        CHECK_STATUS(stack_pop(&s, &value), STACK_OK);
        CHECK_INT(value, expected[i]);
    }
    CHECK_INT(stack_size(&s), 0);
    CHECK_STATUS(stack_pop(&s, &value), STACK_ERR_EMPTY);
}

static void test_lifo_pop_until_empty(void)
{
    int_stack s;
    int value = 0;

    stack_init(&s);
    CHECK_STATUS(stack_push(&s, 11), STACK_OK);
    CHECK_STATUS(stack_push(&s, 22), STACK_OK);
    CHECK_STATUS(stack_push(&s, 33), STACK_OK);

    CHECK_STATUS(stack_pop(&s, &value), STACK_OK);
    CHECK_INT(value, 33);
    CHECK_INT(stack_size(&s), 2);

    value = 0;
    CHECK_STATUS(stack_pop(&s, &value), STACK_OK);
    CHECK_INT(value, 22);
    CHECK_INT(stack_size(&s), 1);

    value = 0;
    CHECK_STATUS(stack_pop(&s, &value), STACK_OK);
    CHECK_INT(value, 11);
    CHECK_INT(stack_size(&s), 0);
    CHECK_INT(stack_is_empty(&s), 1);
    CHECK_STATUS(stack_pop(&s, &value), STACK_ERR_EMPTY);
}

static void test_duplicate_values(void)
{
    int_stack s;
    int value = 0;
    int i;

    stack_init(&s);
    for (i = 0; i < 3; ++i) {
        CHECK_STATUS(stack_push(&s, 7), STACK_OK);
    }
    CHECK_INT(stack_size(&s), 3);

    for (i = 0; i < 3; ++i) {
        value = 0;
        CHECK_STATUS(stack_pop(&s, &value), STACK_OK);
        CHECK_INT(value, 7);
    }
    CHECK_INT(stack_size(&s), 0);
    CHECK_INT(stack_is_empty(&s), 1);
    CHECK_STATUS(stack_pop(&s, &value), STACK_ERR_EMPTY);
}

static void test_pop_then_reuse(void)
{
    int_stack s;
    int value = 0;

    stack_init(&s);
    CHECK_STATUS(stack_push(&s, 1), STACK_OK);
    CHECK_STATUS(stack_push(&s, 2), STACK_OK);
    CHECK_STATUS(stack_pop(&s, &value), STACK_OK);
    CHECK_INT(value, 2);
    CHECK_INT(stack_size(&s), 1);

    CHECK_STATUS(stack_push(&s, 3), STACK_OK);
    CHECK_INT(stack_size(&s), 2);
    CHECK_STATUS(stack_top(&s, &value), STACK_OK);
    CHECK_INT(value, 3);

    CHECK_STATUS(stack_pop(&s, &value), STACK_OK);
    CHECK_INT(value, 3);
    CHECK_STATUS(stack_pop(&s, &value), STACK_OK);
    CHECK_INT(value, 1);
    CHECK_INT(stack_size(&s), 0);
}

static void test_null_arguments(void)
{
    int_stack s;
    int value = 77;

    stack_init(&s);
    CHECK_STATUS(stack_push(NULL, 5), STACK_ERR_NULL);
    CHECK_STATUS(stack_pop(NULL, &value), STACK_ERR_NULL);
    CHECK_STATUS(stack_top(NULL, &value), STACK_ERR_NULL);
    CHECK_INT(value, 77);

    CHECK_STATUS(stack_pop(&s, NULL), STACK_ERR_NULL);
    CHECK_STATUS(stack_top(&s, NULL), STACK_ERR_NULL);
    CHECK_INT(stack_size(&s), 0);

    CHECK_STATUS(stack_push(&s, 9), STACK_OK);
    CHECK_STATUS(stack_pop(&s, NULL), STACK_ERR_NULL);
    CHECK_STATUS(stack_top(&s, NULL), STACK_ERR_NULL);
    CHECK_INT(stack_size(&s), 1);
    CHECK_STATUS(stack_top(&s, &value), STACK_OK);
    CHECK_INT(value, 9);

    stack_init(NULL);
}

static void test_top_reflects_latest(void)
{
    int_stack s;
    int value = 0;

    stack_init(&s);
    CHECK_STATUS(stack_push(&s, 5), STACK_OK);
    CHECK_STATUS(stack_push(&s, 6), STACK_OK);

    CHECK_STATUS(stack_top(&s, &value), STACK_OK);
    CHECK_INT(value, 6);
    CHECK_INT(stack_size(&s), 2);

    value = 0;
    CHECK_STATUS(stack_top(&s, &value), STACK_OK);
    CHECK_INT(value, 6);
    CHECK_INT(stack_size(&s), 2);

    CHECK_STATUS(stack_pop(&s, &value), STACK_OK);
    CHECK_INT(value, 6);
    value = 0;
    CHECK_STATUS(stack_top(&s, &value), STACK_OK);
    CHECK_INT(value, 5);
    CHECK_INT(stack_size(&s), 1);
}

int main(void)
{
    static const test_case cases[] = {
        {"test_init_and_empty", test_init_and_empty},
        {"test_empty_pop_and_top", test_empty_pop_and_top},
        {"test_single_push_pop_top", test_single_push_pop_top},
        {"test_push_to_capacity", test_push_to_capacity},
        {"test_full_push_is_atomic", test_full_push_is_atomic},
        {"test_lifo_pop_until_empty", test_lifo_pop_until_empty},
        {"test_duplicate_values", test_duplicate_values},
        {"test_pop_then_reuse", test_pop_then_reuse},
        {"test_null_arguments", test_null_arguments},
        {"test_top_reflects_latest", test_top_reflects_latest}
    };

    return test_run_all(cases, sizeof(cases) / sizeof(cases[0]));
}
