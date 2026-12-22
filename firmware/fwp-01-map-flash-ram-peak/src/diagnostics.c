#include "diagnostics.h"

#if !defined(CONFIG_EXTRA_LUT)
#define CONFIG_EXTRA_LUT 0
#endif

uint32_t diag_enabled = 1u;
uint8_t diag_events[512];

#if CONFIG_EXTRA_LUT
uint8_t diag_snapshot[2048];
#endif

void diagnostics_init(void)
{
    diag_events[0] = 0xa5u;
}

uint32_t diagnostics_record(uint32_t value)
{
    diag_events[(value >> 4) & 511u] = (uint8_t)value;
    return value + diag_events[0] + diag_enabled;
}

uint32_t diagnostics_snapshot(uint32_t value)
{
#if CONFIG_EXTRA_LUT
    diag_snapshot[value & 2047u] = (uint8_t)(value >> 8);
    return value ^ diag_snapshot[value & 2047u];
#else
    return value ^ 0x5aa5u;
#endif
}
