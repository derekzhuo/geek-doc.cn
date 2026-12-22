#ifndef GROWTH_ARRAY_H
#define GROWTH_ARRAY_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Rational growth factors. phi is the fixed-point approximation 809/500,
 * chosen so every capacity uses the same exact ceiling rule.
 */
typedef enum growth_factor {
    GROWTH_1_5 = 0,
    GROWTH_2 = 1,
    GROWTH_PHI = 2
} growth_factor;

typedef struct growth_array {
    uint64_t *data;
    size_t size;
    size_t capacity;
    size_t peak_capacity;
    size_t peak_transient_slots;
    growth_factor factor;

    size_t growth_count;
    uint64_t moved_elements;
} growth_array;

typedef enum growth_status {
    GROWTH_OK = 0,
    GROWTH_ERR_NULL = -1,
    GROWTH_ERR_OVERFLOW = -2,
    GROWTH_ERR_NOMEM = -3,
    GROWTH_ERR_INDEX = -4,
    GROWTH_ERR_ARGUMENT = -5
} growth_status;

/* Largest element count for which a uint64_t buffer fits in size_t bytes. */
#define GROWTH_MAX_CAPACITY ((size_t)(SIZE_MAX / sizeof(uint64_t)))

const char *growth_factor_label(growth_factor factor);
const char *growth_factor_rational(growth_factor factor);

/*
 * ceil(old * p / q), evaluated without overflowing old * p.
 * Returns GROWTH_ERR_OVERFLOW if the result exceeds GROWTH_MAX_CAPACITY.
 */
growth_status growth_next_capacity(size_t old_capacity, growth_factor factor,
                                   size_t *out_capacity);

/* The initial allocation is separate from later growth events. */
growth_status growth_array_init(growth_array *a, growth_factor factor,
                                size_t initial_capacity);
void growth_array_free(growth_array *a);

/* When full, allocate a new buffer, copy all old elements, then free old. */
growth_status growth_array_push(growth_array *a, uint64_t value);
growth_status growth_array_get(const growth_array *a, size_t index,
                               uint64_t *out_value);

#ifdef __cplusplus
}
#endif

#endif
