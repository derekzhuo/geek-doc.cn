#include "int_array.h"

#include <stdint.h>
#include <stdlib.h>

#define DA_INITIAL_CAPACITY 4u
#define DA_MAX_CAPACITY (SIZE_MAX / sizeof(int))

struct int_array {
    int *data;
    size_t size;
    size_t capacity;
};

da_status da_create(size_t initial_capacity, int_array **out) {
    int_array *a;

    if (out == NULL) {
        return DA_ERR_NULL;
    }
    *out = NULL;

    if (initial_capacity > DA_MAX_CAPACITY) {
        return DA_ERR_OVERFLOW;
    }

    a = malloc(sizeof(*a));
    if (a == NULL) {
        return DA_ERR_NOMEM;
    }

    a->data = NULL;
    a->size = 0;
    a->capacity = 0;

    if (initial_capacity > 0) {
        a->data = malloc(initial_capacity * sizeof(*a->data));
        if (a->data == NULL) {
            free(a);
            return DA_ERR_NOMEM;
        }
        a->capacity = initial_capacity;
    }

    *out = a;
    return DA_OK;
}

da_status da_push(int_array *a, int value) {
    size_t new_capacity;
    int *new_data;

    if (a == NULL) {
        return DA_ERR_NULL;
    }

    if (a->size == a->capacity) {
        if (a->capacity > DA_MAX_CAPACITY / 2) {
            return DA_ERR_OVERFLOW;
        }

        new_capacity = a->capacity == 0
                           ? DA_INITIAL_CAPACITY
                           : a->capacity * 2;
        if (new_capacity > DA_MAX_CAPACITY) {
            return DA_ERR_OVERFLOW;
        }

        /*
         * 只让临时指针接收 realloc 的结果。失败时原 data 仍然有效，
         * 因此不能直接写成 a->data = realloc(a->data, ...)。
         */
        new_data = realloc(a->data, new_capacity * sizeof(*new_data));
        if (new_data == NULL) {
            return DA_ERR_NOMEM;
        }

        a->data = new_data;
        a->capacity = new_capacity;
    }

    a->data[a->size] = value;
    a->size++;
    return DA_OK;
}

da_status da_get(const int_array *a, size_t index, int *out) {
    if (a == NULL || out == NULL) {
        return DA_ERR_NULL;
    }
    if (index >= a->size) {
        return DA_ERR_INDEX;
    }

    *out = a->data[index];
    return DA_OK;
}

da_status da_set(int_array *a, size_t index, int value) {
    if (a == NULL) {
        return DA_ERR_NULL;
    }
    if (index >= a->size) {
        return DA_ERR_INDEX;
    }

    a->data[index] = value;
    return DA_OK;
}

da_status da_pop(int_array *a, int *out) {
    if (a == NULL || out == NULL) {
        return DA_ERR_NULL;
    }
    if (a->size == 0) {
        return DA_ERR_EMPTY;
    }

    *out = a->data[a->size - 1];
    a->size--;
    return DA_OK;
}

size_t da_size(const int_array *a) {
    return a->size;
}

size_t da_capacity(const int_array *a) {
    return a->capacity;
}

void da_free(int_array **a) {
    if (a == NULL || *a == NULL) {
        return;
    }

    free((*a)->data);
    free(*a);
    *a = NULL;
}
