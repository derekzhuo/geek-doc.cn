#include "void_stack.h"

void push_any_object_pointer(void_stack *stack, const char *value) {
    (void)void_stack_push(stack, &value);
}
