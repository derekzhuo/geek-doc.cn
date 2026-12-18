#ifndef DS004_MACRO_STACK_H
#define DS004_MACRO_STACK_H

#include <stddef.h>
#include <stdint.h>
#include "stack_types.h"

#ifdef __cplusplus
extern "C" {
#endif

#define MACRO_STACK_DECLARE(prefix, T)                                       \
    typedef struct prefix##_stack {                                           \
        T *values;                                                            \
        size_t length;                                                        \
        size_t capacity;                                                      \
    } prefix##_stack;                                                         \
    int prefix##_stack_init(prefix##_stack *s);                               \
    void prefix##_stack_destroy(prefix##_stack *s);                           \
    int prefix##_stack_push(prefix##_stack *s, T value);                     \
    int prefix##_stack_pop(prefix##_stack *s, T *out);                       \
    size_t prefix##_stack_size(const prefix##_stack *s);

MACRO_STACK_DECLARE(u64, uint64_t)
MACRO_STACK_DECLARE(u32, uint32_t)
MACRO_STACK_DECLARE(big, BigValue)

#ifdef __cplusplus
}
#endif

#endif
