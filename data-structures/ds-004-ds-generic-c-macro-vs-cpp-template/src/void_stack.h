#ifndef DS004_VOID_STACK_H
#define DS004_VOID_STACK_H

#include <stddef.h>
#include <stdint.h>
#include "stack_types.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*void_stack_copy_fn)(void *dst, const void *src);

typedef struct void_stack {
    unsigned char *values;
    size_t length;
    size_t capacity;
    size_t elem_size;
    void_stack_copy_fn copy;
} void_stack;

int void_stack_init(void_stack *s, size_t elem_size, void_stack_copy_fn copy);
void void_stack_destroy(void_stack *s);
int void_stack_push(void_stack *s, const void *value);
int void_stack_pop(void_stack *s, void *out);
size_t void_stack_size(const void_stack *s);

void void_stack_copy_u64(void *dst, const void *src);
void void_stack_copy_u32(void *dst, const void *src);
void void_stack_copy_big(void *dst, const void *src);

#ifdef __cplusplus
}
#endif

#endif
