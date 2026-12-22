#include "support.h"

uint16_t checksum_fletcher16(const uint8_t *data, uint32_t length)
{
    uint16_t sum1 = 0u;
    uint16_t sum2 = 0u;
    uint32_t i;

    for (i = 0; i < length; ++i) {
        sum1 = (uint16_t)(sum1 + data[i]);
        if (sum1 >= 255u) {
            sum1 = (uint16_t)(sum1 - 255u);
        }
        sum2 = (uint16_t)(sum2 + sum1);
        if (sum2 >= 255u) {
            sum2 = (uint16_t)(sum2 - 255u);
        }
    }
    return (uint16_t)((sum2 << 8) | sum1);
}

uint32_t checksum_crc32(const uint8_t *data, uint32_t length)
{
    uint32_t crc = 0xffffffffu;
    uint32_t i;
    uint32_t bit;

    for (i = 0; i < length; ++i) {
        crc ^= data[i];
        for (bit = 0; bit < 8u; ++bit) {
            crc = (crc >> 1) ^ (0xedb88320u & (0u - (crc & 1u)));
        }
    }
    return ~crc;
}
