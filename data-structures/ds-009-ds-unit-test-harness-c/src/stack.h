#ifndef INT_STACK_H
#define INT_STACK_H

#include <stddef.h>

#define STACK_CAPACITY 4

typedef enum {
    STACK_OK = 0,
    STACK_ERR_NULL = -1,
    STACK_ERR_FULL = -2,
    STACK_ERR_EMPTY = -3
} stack_status;

typedef struct {
    int values[STACK_CAPACITY];
    size_t size;
} int_stack;

/* s 为 NULL 时不执行任何操作。 */
void stack_init(int_stack *s);

/* 失败时不修改栈；pop/top 的 out 为 NULL 也返回 STACK_ERR_NULL。 */
stack_status stack_push(int_stack *s, int value);
stack_status stack_pop(int_stack *s, int *out);
stack_status stack_top(const int_stack *s, int *out);

/* 这三个查询函数要求 s 非 NULL；空栈和满栈分别返回 1。 */
size_t stack_size(const int_stack *s);
int stack_is_empty(const int_stack *s);
int stack_is_full(const int_stack *s);

#endif
