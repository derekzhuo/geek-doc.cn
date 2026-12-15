#ifndef CACHE_LOCALITY_H
#define CACHE_LOCALITY_H

#include <stddef.h>
#include <stdint.h>

typedef enum {
    MODE_ARRAY,
    MODE_HEAP,
    MODE_POOL,
    MODE_SHUFFLED
} benchmark_mode;

typedef struct node {
    uint64_t value;
    struct node *next;
} node;

typedef struct {
    benchmark_mode mode;
    size_t n;
    uint64_t *array;
    node *pool;
    node *head;
    size_t requested_bytes;
    size_t usable_bytes;
} workload;

const char *mode_name(benchmark_mode mode);
int parse_mode(const char *text, benchmark_mode *mode);
uint64_t expected_checksum(size_t n);
void deterministic_permutation(size_t *items, size_t n, uint64_t seed);

int workload_build(workload *w, benchmark_mode mode, size_t n, uint64_t seed);
void workload_free(workload *w);
int workload_validate(const workload *w);
uint64_t traverse_once(const workload *w);
size_t process_rss_kib(void);

typedef struct {
    size_t forward_edges;
    size_t backward_edges;
    size_t same_first_distance_edges;
    uintptr_t first_distance_bytes;
    double mean_distance_bytes;
} layout_stats;

layout_stats measure_layout(const workload *w);

#endif
