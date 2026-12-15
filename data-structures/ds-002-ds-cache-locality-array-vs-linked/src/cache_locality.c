#define _GNU_SOURCE

#include "cache_locality.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(__GLIBC__)
#include <malloc.h>
#define USABLE_SIZE(ptr) malloc_usable_size(ptr)
#else
#define USABLE_SIZE(ptr) 0
#endif

const char *mode_name(benchmark_mode mode)
{
    switch (mode) {
    case MODE_ARRAY:
        return "array";
    case MODE_HEAP:
        return "heap";
    case MODE_POOL:
        return "pool";
    case MODE_SHUFFLED:
        return "shuffled";
    }
    return "unknown";
}

int parse_mode(const char *text, benchmark_mode *mode)
{
    if (strcmp(text, "array") == 0) {
        *mode = MODE_ARRAY;
    } else if (strcmp(text, "heap") == 0) {
        *mode = MODE_HEAP;
    } else if (strcmp(text, "pool") == 0) {
        *mode = MODE_POOL;
    } else if (strcmp(text, "shuffled") == 0) {
        *mode = MODE_SHUFFLED;
    } else {
        return 0;
    }
    return 1;
}

uint64_t expected_checksum(size_t n)
{
    uint64_t a = (uint64_t)n;
    return a * (a + 1U) / 2U;
}

static uint64_t next_random(uint64_t *state)
{
    uint64_t z;
    *state += UINT64_C(0x9e3779b97f4a7c15);
    z = *state;
    z = (z ^ (z >> 30)) * UINT64_C(0xbf58476d1ce4e5b9);
    z = (z ^ (z >> 27)) * UINT64_C(0x94d049bb133111eb);
    return z ^ (z >> 31);
}

static void shuffle(size_t *items, size_t n, uint64_t seed)
{
    size_t i;
    uint64_t state = seed;
    for (i = n; i > 1; --i) {
        size_t j = (size_t)(next_random(&state) % i);
        size_t temporary = items[i - 1];
        items[i - 1] = items[j];
        items[j] = temporary;
    }
}

void deterministic_permutation(size_t *items, size_t n, uint64_t seed)
{
    shuffle(items, n, seed);
}

static int allocate_array(workload *w)
{
    size_t i;
    if (w->n > SIZE_MAX / sizeof(uint64_t)) {
        return 0;
    }
    w->requested_bytes = w->n * sizeof(uint64_t);
    w->array = malloc(w->requested_bytes);
    if (w->array == NULL) {
        return 0;
    }
    w->usable_bytes = USABLE_SIZE(w->array);
    for (i = 0; i < w->n; ++i) {
        w->array[i] = i + 1U;
    }
    return 1;
}

static int allocate_pool(workload *w)
{
    size_t i;
    if (w->n > SIZE_MAX / sizeof(node)) {
        return 0;
    }
    w->requested_bytes = w->n * sizeof(node);
    w->pool = malloc(w->requested_bytes);
    if (w->pool == NULL) {
        return 0;
    }
    w->usable_bytes = USABLE_SIZE(w->pool);
    for (i = 0; i < w->n; ++i) {
        w->pool[i].value = i + 1U;
        w->pool[i].next = (i + 1 < w->n) ? &w->pool[i + 1] : NULL;
    }
    w->head = &w->pool[0];
    return 1;
}

static int allocate_heap(workload *w)
{
    size_t i;
    node *previous = NULL;
    w->requested_bytes = w->n * sizeof(node);
    for (i = 0; i < w->n; ++i) {
        node *current = malloc(sizeof(node));
        if (current == NULL) {
            return 0;
        }
        current->value = i + 1U;
        current->next = NULL;
        w->usable_bytes += USABLE_SIZE(current);
        if (previous == NULL) {
            w->head = current;
        } else {
            previous->next = current;
        }
        previous = current;
    }
    return 1;
}

static int allocate_shuffled(workload *w, uint64_t seed)
{
    size_t i;
    size_t *order = NULL;
    node **logical = NULL;

    if (w->n > SIZE_MAX / sizeof(*order) || w->n > SIZE_MAX / sizeof(*logical)) {
        return 0;
    }
    order = malloc(w->n * sizeof(*order));
    logical = malloc(w->n * sizeof(*logical));
    if (order == NULL || logical == NULL) {
        free(order);
        free(logical);
        return 0;
    }
    for (i = 0; i < w->n; ++i) {
        order[i] = i;
    }
    shuffle(order, w->n, seed);

    w->requested_bytes = w->n * sizeof(node);
    for (i = 0; i < w->n; ++i) {
        node *current = malloc(sizeof(node));
        if (current == NULL) {
            free(order);
            free(logical);
            return 0;
        }
        logical[order[i]] = current;
        w->usable_bytes += USABLE_SIZE(current);
    }
    for (i = 0; i < w->n; ++i) {
        logical[i]->value = i + 1U;
        logical[i]->next = (i + 1 < w->n) ? logical[i + 1] : NULL;
    }
    w->head = logical[0];
    free(order);
    free(logical);
    return 1;
}

int workload_build(workload *w, benchmark_mode mode, size_t n, uint64_t seed)
{
    memset(w, 0, sizeof(*w));
    if (n == 0) {
        return 0;
    }
    w->mode = mode;
    w->n = n;
    switch (mode) {
    case MODE_ARRAY:
        return allocate_array(w);
    case MODE_POOL:
        return allocate_pool(w);
    case MODE_HEAP:
        return allocate_heap(w);
    case MODE_SHUFFLED:
        return allocate_shuffled(w, seed);
    }
    return 0;
}

void workload_free(workload *w)
{
    if (w->mode == MODE_HEAP || w->mode == MODE_SHUFFLED) {
        node *current = w->head;
        while (current != NULL) {
            node *next = current->next;
            free(current);
            current = next;
        }
    }
    free(w->array);
    free(w->pool);
    memset(w, 0, sizeof(*w));
}

__attribute__((noinline)) static uint64_t traverse_array(const uint64_t *array, size_t n)
{
    size_t i;
    uint64_t sum = 0;
    for (i = 0; i < n; ++i) {
        sum += array[i];
    }
    return sum;
}

__attribute__((noinline)) static uint64_t traverse_list(const node *head)
{
    const node *current;
    uint64_t sum = 0;
    for (current = head; current != NULL; current = current->next) {
        sum += current->value;
    }
    return sum;
}

uint64_t traverse_once(const workload *w)
{
    if (w->mode == MODE_ARRAY) {
        return traverse_array(w->array, w->n);
    }
    return traverse_list(w->head);
}

int workload_validate(const workload *w)
{
    size_t i;
    if (w->mode == MODE_ARRAY) {
        for (i = 0; i < w->n; ++i) {
            if (w->array[i] != i + 1U) {
                return 0;
            }
        }
        return 1;
    }
    {
        const node *current = w->head;
        for (i = 0; i < w->n; ++i) {
            if (current == NULL || current->value != i + 1U) {
                return 0;
            }
            if (w->mode == MODE_POOL && current != &w->pool[i]) {
                return 0;
            }
            current = current->next;
        }
        if (current != NULL) {
            return 0;
        }
    }
    return traverse_once(w) == expected_checksum(w->n);
}

size_t process_rss_kib(void)
{
    FILE *status = fopen("/proc/self/status", "r");
    char line[256];
    size_t rss = 0;
    if (status == NULL) {
        return 0;
    }
    while (fgets(line, sizeof(line), status) != NULL) {
        if (strncmp(line, "VmRSS:", 6) == 0) {
            if (sscanf(line + 6, "%zu", &rss) != 1) {
                rss = 0;
            }
            break;
        }
    }
    fclose(status);
    return rss;
}

layout_stats measure_layout(const workload *w)
{
    layout_stats stats;
    const node *previous;
    const node *current;
    size_t edges = 0;
    double total_distance = 0.0;

    memset(&stats, 0, sizeof(stats));
    if (w->mode == MODE_ARRAY) {
        stats.forward_edges = w->n - 1;
        stats.same_first_distance_edges = w->n - 1;
        stats.first_distance_bytes = sizeof(uint64_t);
        stats.mean_distance_bytes = sizeof(uint64_t);
        return stats;
    }

    previous = w->head;
    current = w->head == NULL ? NULL : w->head->next;
    while (current != NULL) {
        uintptr_t previous_address = (uintptr_t)previous;
        uintptr_t current_address = (uintptr_t)current;
        uintptr_t distance = current_address > previous_address
                             ? current_address - previous_address
                             : previous_address - current_address;
        if (current_address > previous_address) {
            ++stats.forward_edges;
        } else {
            ++stats.backward_edges;
        }
        if (edges == 0) {
            stats.first_distance_bytes = distance;
            stats.same_first_distance_edges = 1;
        } else if (distance == stats.first_distance_bytes) {
            ++stats.same_first_distance_edges;
        }
        total_distance += (double)distance;
        ++edges;
        previous = current;
        current = current->next;
    }
    if (edges > 0) {
        stats.mean_distance_bytes = total_distance / (double)edges;
    }
    return stats;
}
