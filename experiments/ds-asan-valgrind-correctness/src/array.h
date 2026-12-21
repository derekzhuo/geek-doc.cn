#ifndef DS005_ARRAY_H
#define DS005_ARRAY_H

#include <stddef.h>
#include <stdint.h>

typedef struct {
    uint64_t *data;
    size_t len;
    size_t cap;
} DArray;

void array_init(DArray *a);
int array_reserve(DArray *a, size_t needed);
int array_push(DArray *a, uint64_t value);
uint64_t array_get(const DArray *a, size_t index);
int array_pop(DArray *a, uint64_t *value);
void array_free(DArray *a);

#endif
