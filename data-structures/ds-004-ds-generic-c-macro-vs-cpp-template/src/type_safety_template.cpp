#include "template_stack.hpp"

void push_non_integer_pointer(TemplateStack<uint64_t> &stack) {
    const char *value = "not a uint64_t";
    (void)stack.push(value);
}
