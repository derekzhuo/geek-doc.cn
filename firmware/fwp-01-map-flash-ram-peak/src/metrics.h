#ifndef FWP01_METRICS_H
#define FWP01_METRICS_H

#include "fwp_types.h"

#define METRIC_COUNT 32u

extern uint32_t metrics_scale;
extern uint32_t metrics_work[METRIC_COUNT];

void metrics_init(void);
uint32_t metrics_process(uint32_t seed);
uint32_t metrics_extra_lookup(uint32_t index);

#endif
