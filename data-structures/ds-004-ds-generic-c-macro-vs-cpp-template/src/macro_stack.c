#include "macro_stack.h"

#include <stdlib.h>

#define MACRO_STACK_DEFINE(prefix, T)                                         \
    static int prefix##_stack_reserve(prefix##_stack *s, size_t needed) {     \
        size_t new_capacity = s->capacity == 0 ? 8 : s->capacity;             \
        void *grown;                                                          \
        while (new_capacity < needed) {                                       \
            if (new_capacity > SIZE_MAX / 2) return 0;                       \
            new_capacity *= 2;                                                \
        }                                                                     \
        if (new_capacity > SIZE_MAX / sizeof(T)) return 0;                    \
        grown = realloc(s->values, new_capacity * sizeof(T));                 \
        if (grown == NULL) return 0;                                          \
        s->values = (T *)grown;                                               \
        s->capacity = new_capacity;                                           \
        return 1;                                                             \
    }                                                                         \
    int prefix##_stack_init(prefix##_stack *s) {                              \
        s->values = NULL;                                                     \
        s->length = 0;                                                        \
        s->capacity = 0;                                                      \
        return 1;                                                             \
    }                                                                         \
    void prefix##_stack_destroy(prefix##_stack *s) {                          \
        free(s->values);                                                      \
        s->values = NULL;                                                     \
        s->length = 0;                                                        \
        s->capacity = 0;                                                      \
    }                                                                         \
    int prefix##_stack_push(prefix##_stack *s, T value) {                     \
        if (s->length == s->capacity &&                                        \
            !prefix##_stack_reserve(s, s->length + 1)) {                      \
            return 0;                                                         \
        }                                                                     \
        s->values[s->length++] = value;                                       \
        return 1;                                                             \
    }                                                                         \
    int prefix##_stack_pop(prefix##_stack *s, T *out) {                       \
        if (s->length == 0 || out == NULL) return 0;                          \
        *out = s->values[--s->length];                                        \
        return 1;                                                             \
    }                                                                         \
    size_t prefix##_stack_size(const prefix##_stack *s) {                    \
        return s->length;                                                     \
    }

MACRO_STACK_DEFINE(u64, uint64_t)

#if STACK_TYPE_COUNT >= 3
MACRO_STACK_DEFINE(u32, uint32_t)
MACRO_STACK_DEFINE(big, BigValue)
#endif
