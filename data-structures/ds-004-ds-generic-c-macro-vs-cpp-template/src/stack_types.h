#ifndef DS004_STACK_TYPES_H
#define DS004_STACK_TYPES_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct BigValue {
    uint64_t a;
    uint64_t b;
    uint64_t c;
} BigValue;

#ifdef __cplusplus
}
#endif

#endif
