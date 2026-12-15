#include "big_o.h"

#include <stdlib.h>

static uint64_t rng_state;

static uint32_t next_random(void)
{
    uint64_t z = (rng_state += UINT64_C(0x9e3779b97f4a7c15));
    z = (z ^ (z >> 30)) * UINT64_C(0xbf58476d1ce4e5b9);
    z = (z ^ (z >> 27)) * UINT64_C(0x94d049bb133111eb);
    return (uint32_t)(z ^ (z >> 31));
}

int workload_init(workload *w, case_id id, size_t n)
{
    if (w == NULL || n == 0) {
        return -1;
    }
    if (id == CASE_CONSTANT && (n & (n - 1)) != 0) {
        return -1;
    }

    w->id = id;
    w->n = n;
    w->queries = NULL;
    w->data = malloc(n * sizeof(*w->data));
    if (w->data == NULL) {
        return -1;
    }

    for (size_t i = 0; i < n; ++i) {
        w->data[i] = (uint32_t)(2 * i);
    }

    if (id == CASE_BINARY) {
        w->queries = malloc(QUERY_COUNT * sizeof(*w->queries));
        if (w->queries == NULL) {
            free(w->data);
            w->data = NULL;
            return -1;
        }
        rng_state = UINT64_C(0xd1b54a32d192ed03);
        for (size_t i = 0; i < QUERY_COUNT; ++i) {
            uint64_t range = 2 * (uint64_t)n + 1;
            w->queries[i] = next_random() % range;
        }
    }

    return 0;
}

void workload_free(workload *w)
{
    if (w == NULL) {
        return;
    }
    free(w->queries);
    free(w->data);
    w->queries = NULL;
    w->data = NULL;
}

size_t lower_bound_binary(const uint32_t *data, size_t n, uint32_t key)
{
    size_t low = 0;
    size_t high = n;

    while (low < high) {
        size_t middle = low + (high - low) / 2;
        if (data[middle] < key) {
            low = middle + 1;
        } else {
            high = middle;
        }
    }
    return low;
}

static uint64_t run_constant(const workload *w, uint64_t repetitions)
{
    uint32_t index = 0x12345678u ^ (uint32_t)w->n;
    uint64_t sum = 0;
    const uint32_t mask = (uint32_t)(w->n - 1);

    for (uint64_t r = 0; r < repetitions; ++r) {
        for (uint32_t k = 0; k < ACCESS_BATCH; ++k) {
            index ^= index << 13;
            index ^= index >> 17;
            index ^= index << 5;
            sum += w->data[index & mask];
        }
    }
    return sum;
}

static uint64_t run_binary(const workload *w, uint64_t repetitions)
{
    uint64_t sum = 0;

    for (uint64_t r = 0; r < repetitions; ++r) {
        for (size_t q = 0; q < QUERY_COUNT; ++q) {
            uint32_t key = w->queries[q];
            size_t position = lower_bound_binary(w->data, w->n, key);
            uint32_t found = 0;
            if (position < w->n && w->data[position] == key) {
                found = (uint32_t)position + 1u;
            }
            sum += found;
        }
    }
    return sum;
}

static uint64_t run_linear(const workload *w, uint64_t repetitions)
{
    uint64_t sum = 0;

    for (uint64_t r = 0; r < repetitions; ++r) {
        for (size_t i = 0; i < w->n; ++i) {
            sum += w->data[i];
        }
    }
    return sum;
}

static uint64_t run_quadratic(const workload *w, uint64_t repetitions)
{
    uint64_t sum = 0;

    for (uint64_t r = 0; r < repetitions; ++r) {
        for (size_t i = 0; i < w->n; ++i) {
            uint32_t left = w->data[i];
            for (size_t j = i + 1; j < w->n; ++j) {
                sum += left ^ w->data[j];
            }
        }
    }
    return sum;
}

uint64_t run_workload(const workload *w, uint64_t repetitions)
{
    switch (w->id) {
    case CASE_CONSTANT:
        return run_constant(w, repetitions);
    case CASE_BINARY:
        return run_binary(w, repetitions);
    case CASE_LINEAR:
        return run_linear(w, repetitions);
    case CASE_QUADRATIC:
        return run_quadratic(w, repetitions);
    }
    return 0;
}

const char *case_name(case_id id)
{
    switch (id) {
    case CASE_CONSTANT:
        return "constant";
    case CASE_BINARY:
        return "binary";
    case CASE_LINEAR:
        return "linear";
    case CASE_QUADRATIC:
        return "quadratic";
    }
    return "unknown";
}

const char *case_unit(case_id id)
{
    switch (id) {
    case CASE_CONSTANT:
        return "access";
    case CASE_BINARY:
        return "search";
    case CASE_LINEAR:
        return "scan";
    case CASE_QUADRATIC:
        return "pass";
    }
    return "operation";
}

uint64_t timed_operations(const workload *w, uint64_t repetitions)
{
    switch (w->id) {
    case CASE_CONSTANT:
        return repetitions * ACCESS_BATCH;
    case CASE_BINARY:
        return repetitions * QUERY_COUNT;
    case CASE_LINEAR:
    case CASE_QUADRATIC:
        return repetitions;
    }
    return repetitions;
}

uint64_t work_per_operation(const workload *w)
{
    switch (w->id) {
    case CASE_CONSTANT:
    case CASE_BINARY:
        return 1;
    case CASE_LINEAR:
        return w->n;
    case CASE_QUADRATIC:
        return (uint64_t)w->n * (w->n - 1) / 2;
    }
    return 1;
}
