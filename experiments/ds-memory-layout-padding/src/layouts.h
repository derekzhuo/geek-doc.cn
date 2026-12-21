#ifndef DS_MEMORY_LAYOUT_PADDING_LAYOUTS_H
#define DS_MEMORY_LAYOUT_PADDING_LAYOUTS_H

#include <stdint.h>

typedef struct layout_ordered {
    uint64_t timestamp;
    uint64_t reading;
    uint32_t status;
    uint16_t flags;
    uint8_t kind;
} Ordered;

typedef struct layout_interleaved {
    uint8_t kind;
    uint64_t timestamp;
    uint16_t flags;
    uint32_t status;
    uint64_t reading;
} Interleaved;

typedef struct layout_scattered {
    uint32_t status;
    uint64_t timestamp;
    uint16_t flags;
    uint64_t reading;
    uint8_t kind;
} Scattered;

#endif
