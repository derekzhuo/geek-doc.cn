#include "metrics.h"

#if !defined(CONFIG_EXTRA_LUT)
#define CONFIG_EXTRA_LUT 0
#endif

uint32_t metrics_scale = 7u;
uint32_t metrics_work[METRIC_COUNT];

static const uint16_t calibration[64] = {
    [0] = 100u,
    [31] = 131u,
    [63] = 163u
};

#if CONFIG_EXTRA_LUT
const uint32_t extra_lut[1024] = {
    [0] = 0x12345678u,
    [512] = 0x9abcdef0u,
    [1023] = 0x0f0f0f0fu
};
#endif

void metrics_init(void)
{
    uint32_t i;

    for (i = 0; i < METRIC_COUNT; ++i) {
        metrics_work[i] = i * 3u + 1u;
    }
}

uint32_t metrics_process(uint32_t seed)
{
    uint32_t sum = seed;
    uint32_t i;

    for (i = 0; i < METRIC_COUNT; ++i) {
        sum += metrics_work[i] + calibration[i * 2u];
        sum ^= (sum << 3) | (sum >> 29);
    }
    return sum * metrics_scale;
}

uint32_t metrics_extra_lookup(uint32_t index)
{
#if CONFIG_EXTRA_LUT
    return extra_lut[index & 1023u];
#else
    return (index * 37u) ^ 0x5a5a0000u;
#endif
}
