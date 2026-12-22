#ifndef FWP01_SUPPORT_H
#define FWP01_SUPPORT_H

#include "fwp_types.h"

uint16_t checksum_fletcher16(const uint8_t *data, uint32_t length);
uint32_t checksum_crc32(const uint8_t *data, uint32_t length);
const uint8_t *font_glyph(uint8_t c);

#endif
