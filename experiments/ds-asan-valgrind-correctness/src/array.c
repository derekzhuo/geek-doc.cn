#include "array.h"

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define ARRAY_INITIAL_CAP 8

void array_init(DArray *a) {
    a->data = NULL;
    a->len = 0;
    a->cap = 0;
}

int array_reserve(DArray *a, size_t needed) {
    if (needed <= a->cap) {
        return 1;
    }

    size_t new_cap = a->cap == 0 ? ARRAY_INITIAL_CAP : a->cap;
    while (new_cap < needed) {
        if (new_cap > SIZE_MAX / 2) {
            new_cap = needed;
            break;
        }
        new_cap *= 2;
    }

    if (new_cap > SIZE_MAX / sizeof(*a->data)) {
        return 0;
    }

    uint64_t *new_data = malloc(new_cap * sizeof(*new_data));
    if (new_data == NULL) {
        return 0;
    }

    if (a->len != 0) {
        memcpy(new_data, a->data, a->len * sizeof(*new_data));
    }
    free(a->data);
    a->data = new_data;
    a->cap = new_cap;
    return 1;
}

int array_push(DArray *a, uint64_t value) {
    if (a->len == a->cap && !array_reserve(a, a->len + 1)) {
        return 0;
    }
    a->data[a->len++] = value;
    return 1;
}

uint64_t array_get(const DArray *a, size_t index) {
    return a->data[index];
}

int array_pop(DArray *a, uint64_t *value) {
    if (a->len == 0) {
        return 0;
    }
    *value = a->data[--a->len];
    return 1;
}

void array_free(DArray *a) {
    free(a->data);
    a->data = NULL;
    a->len = 0;
    a->cap = 0;
}
