#include "growth_array.h"

#include <stdlib.h>
#include <string.h>

typedef struct factor_spec {
    const char *label;
    const char *rational;
    size_t numerator;
    size_t denominator;
} factor_spec;

static const factor_spec FACTORS[] = {
    {"1.5", "3/2", 3, 2},
    {"2", "2/1", 2, 1},
    {"phi", "809/500", 809, 500},
};

static const factor_spec *get_factor(growth_factor factor) {
    if ((int)factor < 0 ||
        (size_t)factor >= sizeof(FACTORS) / sizeof(FACTORS[0])) {
        return NULL;
    }
    return &FACTORS[(size_t)factor];
}

const char *growth_factor_label(growth_factor factor) {
    const factor_spec *spec = get_factor(factor);
    return spec == NULL ? "invalid" : spec->label;
}

const char *growth_factor_rational(growth_factor factor) {
    const factor_spec *spec = get_factor(factor);
    return spec == NULL ? "invalid" : spec->rational;
}

growth_status growth_next_capacity(size_t old_capacity, growth_factor factor,
                                   size_t *out_capacity) {
    const factor_spec *spec = get_factor(factor);
    size_t quotient;
    size_t remainder;
    size_t base;
    size_t remainder_product;
    size_t tail;
    size_t result;

    if (spec == NULL || out_capacity == NULL || old_capacity == 0 ||
        old_capacity > GROWTH_MAX_CAPACITY) {
        return GROWTH_ERR_ARGUMENT;
    }

    /*
     * old * p / q is evaluated as
     *   (old / q) * p + ceil((old % q) * p / q).
     * The first product is checked against GROWTH_MAX_CAPACITY; the second
     * stays small for the three rational factors used here.
     */
    quotient = old_capacity / spec->denominator;
    remainder = old_capacity % spec->denominator;

    if (quotient > GROWTH_MAX_CAPACITY / spec->numerator) {
        return GROWTH_ERR_OVERFLOW;
    }
    base = quotient * spec->numerator;

    if (remainder != 0 &&
        spec->numerator > SIZE_MAX / remainder) {
        return GROWTH_ERR_OVERFLOW;
    }
    remainder_product = remainder * spec->numerator;
    tail = (remainder_product + spec->denominator - 1) /
           spec->denominator;

    if (tail > GROWTH_MAX_CAPACITY - base) {
        return GROWTH_ERR_OVERFLOW;
    }
    result = base + tail;

    /* Every factor is greater than one, so this guards the arithmetic. */
    if (result <= old_capacity) {
        return GROWTH_ERR_OVERFLOW;
    }

    *out_capacity = result;
    return GROWTH_OK;
}

growth_status growth_array_init(growth_array *a, growth_factor factor,
                                size_t initial_capacity) {
    const factor_spec *spec = get_factor(factor);

    if (a == NULL || spec == NULL || initial_capacity == 0 ||
        initial_capacity > GROWTH_MAX_CAPACITY) {
        return GROWTH_ERR_ARGUMENT;
    }

    memset(a, 0, sizeof(*a));
    a->factor = factor;
    a->data = malloc(initial_capacity * sizeof(*a->data));
    if (a->data == NULL) {
        return GROWTH_ERR_NOMEM;
    }

    a->capacity = initial_capacity;
    a->peak_capacity = initial_capacity;
    return GROWTH_OK;
}

void growth_array_free(growth_array *a) {
    if (a == NULL) {
        return;
    }
    free(a->data);
    a->data = NULL;
    a->size = 0;
    a->capacity = 0;
}

growth_status growth_array_push(growth_array *a, uint64_t value) {
    size_t old_capacity;
    size_t new_capacity;
    size_t transient;
    uint64_t *new_data;
    growth_status status;

    if (a == NULL || a->data == NULL) {
        return GROWTH_ERR_NULL;
    }
    if (a->size > a->capacity) {
        return GROWTH_ERR_ARGUMENT;
    }

    if (a->size == a->capacity) {
        old_capacity = a->capacity;
        status = growth_next_capacity(old_capacity, a->factor,
                                      &new_capacity);
        if (status != GROWTH_OK) {
            return status;
        }

        new_data = malloc(new_capacity * sizeof(*new_data));
        if (new_data == NULL) {
            /* The original pointer, length and capacity remain untouched. */
            return GROWTH_ERR_NOMEM;
        }

        memcpy(new_data, a->data, a->size * sizeof(*new_data));
        free(a->data);
        a->data = new_data;
        a->capacity = new_capacity;
        a->peak_capacity = new_capacity;
        a->growth_count++;
        a->moved_elements += (uint64_t)a->size;

        if (old_capacity <= SIZE_MAX - new_capacity) {
            transient = old_capacity + new_capacity;
            if (transient > a->peak_transient_slots) {
                a->peak_transient_slots = transient;
            }
        }
    }

    a->data[a->size] = value;
    a->size++;
    return GROWTH_OK;
}

growth_status growth_array_get(const growth_array *a, size_t index,
                               uint64_t *out_value) {
    if (a == NULL || out_value == NULL) {
        return GROWTH_ERR_NULL;
    }
    if (index >= a->size) {
        return GROWTH_ERR_INDEX;
    }
    *out_value = a->data[index];
    return GROWTH_OK;
}
