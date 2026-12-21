#include <stddef.h>
#include <stdio.h>

#include "layouts.h"

#if defined(__cplusplus)
#define DS_ALIGNOF(type) alignof(type)
#else
#define DS_ALIGNOF(type) _Alignof(type)
#endif

#define PRINT_LAYOUT(type)                                                        \
    do {                                                                          \
        printf("LAYOUT %s sizeof=%zu alignof=%zu\n", #type, sizeof(type),         \
               (size_t)DS_ALIGNOF(type));                                         \
        printf("OFFSET %s timestamp=%zu reading=%zu status=%zu flags=%zu kind=%zu\n", \
               #type, offsetof(type, timestamp), offsetof(type, reading),           \
               offsetof(type, status), offsetof(type, flags), offsetof(type, kind)); \
    } while (0)

int main(void) {
    PRINT_LAYOUT(Ordered);
    PRINT_LAYOUT(Interleaved);
    PRINT_LAYOUT(Scattered);
    return 0;
}
