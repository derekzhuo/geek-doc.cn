#include "void_stack.h"

#include <stdlib.h>
#include <string.h>

static int void_stack_reserve(void_stack *s, size_t needed) {
    size_t new_capacity = s->capacity == 0 ? 8 : s->capacity;
    void *grown;

    while (new_capacity < needed) {
        if (new_capacity > SIZE_MAX / 2) return 0;
        new_capacity *= 2;
    }
    if (new_capacity > SIZE_MAX / s->elem_size) return 0;
    grown = realloc(s->values, new_capacity * s->elem_size);
    if (grown == NULL) return 0;
    s->values = (unsigned char *)grown;
    s->capacity = new_capacity;
    return 1;
}

int void_stack_init(void_stack *s, size_t elem_size, void_stack_copy_fn copy) {
    if (elem_size == 0 || copy == NULL) return 0;
    s->values = NULL;
    s->length = 0;
    s->capacity = 0;
    s->elem_size = elem_size;
    s->copy = copy;
    return 1;
}

void void_stack_destroy(void_stack *s) {
    free(s->values);
    s->values = NULL;
    s->length = 0;
    s->capacity = 0;
}

int void_stack_push(void_stack *s, const void *value) {
    if (value == NULL) return 0;
    if (s->length == s->capacity &&
        !void_stack_reserve(s, s->length + 1)) {
        return 0;
    }
    s->copy(s->values + s->length * s->elem_size, value);
    ++s->length;
    return 1;
}

int void_stack_pop(void_stack *s, void *out) {
    if (s->length == 0 || out == NULL) return 0;
    --s->length;
    s->copy(out, s->values + s->length * s->elem_size);
    return 1;
}

size_t void_stack_size(const void_stack *s) {
    return s->length;
}

void void_stack_copy_u64(void *dst, const void *src) {
    memcpy(dst, src, sizeof(uint64_t));
}

void void_stack_copy_u32(void *dst, const void *src) {
    memcpy(dst, src, sizeof(uint32_t));
}

void void_stack_copy_big(void *dst, const void *src) {
    memcpy(dst, src, sizeof(BigValue));
}
