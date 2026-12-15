#ifndef BIG_O_H
#define BIG_O_H

#include <stddef.h>
#include <stdint.h>

#define ACCESS_BATCH 65536u
#define QUERY_COUNT 65536u

typedef enum {
    CASE_CONSTANT = 0,
    CASE_BINARY = 1,
    CASE_LINEAR = 2,
    CASE_QUADRATIC = 3
} case_id;

typedef struct {
    case_id id;
    size_t n;
    uint32_t *data;
    uint32_t *queries;
} workload;

int workload_init(workload *w, case_id id, size_t n);
void workload_free(workload *w);
uint64_t run_workload(const workload *w, uint64_t repetitions);
size_t lower_bound_binary(const uint32_t *data, size_t n, uint32_t key);
const char *case_name(case_id id);
const char *case_unit(case_id id);
uint64_t timed_operations(const workload *w, uint64_t repetitions);
uint64_t work_per_operation(const workload *w);

#endif
