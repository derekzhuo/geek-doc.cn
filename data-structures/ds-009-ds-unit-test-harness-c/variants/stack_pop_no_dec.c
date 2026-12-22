#include "stack.h"

void stack_init(int_stack *s)
{
    if (s == NULL) {
        return;
    }
    s->size = 0;
}

stack_status stack_push(int_stack *s, int value)
{
    if (s == NULL) {
        return STACK_ERR_NULL;
    }
    if (s->size >= STACK_CAPACITY) {
        return STACK_ERR_FULL;
    }

    s->values[s->size] = value;
    s->size++;
    return STACK_OK;
}

stack_status stack_pop(int_stack *s, int *out)
{
    if (s == NULL || out == NULL) {
        return STACK_ERR_NULL;
    }
    if (s->size == 0) {
        return STACK_ERR_EMPTY;
    }

    *out = s->values[s->size - 1];
    /* negative control: a successful pop must decrement size, but does not */
    return STACK_OK;
}

stack_status stack_top(const int_stack *s, int *out)
{
    if (s == NULL || out == NULL) {
        return STACK_ERR_NULL;
    }
    if (s->size == 0) {
        return STACK_ERR_EMPTY;
    }

    *out = s->values[s->size - 1];
    return STACK_OK;
}

size_t stack_size(const int_stack *s)
{
    return s->size;
}

int stack_is_empty(const int_stack *s)
{
    return s->size == 0;
}

int stack_is_full(const int_stack *s)
{
    return s->size == STACK_CAPACITY;
}
