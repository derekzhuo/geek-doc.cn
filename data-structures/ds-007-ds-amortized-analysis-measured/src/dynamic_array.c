#include "dynamic_array.h"

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define INITIAL_CAPACITY 8

int array_init(uint64_array *a, size_t initial_capacity) {
    if (a == NULL) return 0;
    a->data = NULL;
    a->len = 0;
    a->cap = 0;
    a->expansions = 0;
    a->total_moved = 0;

    if (initial_capacity == 0) return 1;
    if (initial_capacity > SIZE_MAX / sizeof(*a->data)) return 0;
    a->data = malloc(initial_capacity * sizeof(*a->data));
    if (a->data == NULL) return 0;
    a->cap = initial_capacity;
    return 1;
}

void array_free(uint64_array *a) {
    if (a == NULL) return;
    free(a->data);
    a->data = NULL;
    a->len = 0;
    a->cap = 0;
}

int array_push(uint64_array *a, uint64_t value, push_event *event) {
    size_t old_capacity;
    size_t new_capacity;

    if (a == NULL) return 0;
    old_capacity = a->cap;
    if (event != NULL) {
        event->old_capacity = old_capacity;
        event->new_capacity = old_capacity;
        event->moved = 0;
        event->expanded = 0;
    }

    if (a->len == a->cap) {
        uint64_t *new_data;

        if (old_capacity > SIZE_MAX / 2) return 0;
        new_capacity = old_capacity == 0 ? INITIAL_CAPACITY : old_capacity * 2;
        if (new_capacity > SIZE_MAX / sizeof(*new_data)) return 0;

        new_data = malloc(new_capacity * sizeof(*new_data));
        if (new_data == NULL) return 0;

        if (a->len > 0) {
            memcpy(new_data, a->data, a->len * sizeof(*new_data));
        }
        free(a->data);
        a->data = new_data;
        a->cap = new_capacity;
        a->expansions += 1;
        a->total_moved += a->len;

        if (event != NULL) {
            event->new_capacity = new_capacity;
            event->moved = a->len;
            event->expanded = 1;
        }
    }

    a->data[a->len] = value;
    a->len += 1;
    return 1;
}
