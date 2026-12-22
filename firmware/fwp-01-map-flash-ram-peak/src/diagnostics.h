#ifndef FWP01_DIAGNOSTICS_H
#define FWP01_DIAGNOSTICS_H

#include "fwp_types.h"

extern uint32_t diag_enabled;
extern uint8_t diag_events[512];

void diagnostics_init(void);
uint32_t diagnostics_record(uint32_t value);
uint32_t diagnostics_snapshot(uint32_t value);

#endif
