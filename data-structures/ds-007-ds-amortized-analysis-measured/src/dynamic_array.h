#ifndef DS_AMORTIZED_DYNAMIC_ARRAY_H
#define DS_AMORTIZED_DYNAMIC_ARRAY_H

#include <stddef.h>
#include <stdint.h>

typedef struct {
    uint64_t *data;
    size_t len;
    size_t cap;
    size_t expansions;
    size_t total_moved;
} uint64_array;

typedef struct {
    size_t old_capacity;
    size_t new_capacity;
    size_t moved;
    int expanded;
} push_event;

int array_init(uint64_array *a, size_t initial_capacity);
void array_free(uint64_array *a);
int array_push(uint64_array *a, uint64_t value, push_event *event);

#endif
