#include "macro_stack.h"

void push_non_integer_pointer(u64_stack *stack) {
    const char *value = "not a uint64_t";
    (void)u64_stack_push(stack, value);
}
