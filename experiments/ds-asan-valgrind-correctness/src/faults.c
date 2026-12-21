#include "faults.h"

#include <stdio.h>
#include <string.h>

static volatile uint64_t fault_sink;

int inject_fault(DArray *a, const char *name, uint64_t *checksum) {
    if (strcmp(name, "none") == 0) {
        array_free(a);
        return 0;
    }

    if (strcmp(name, "fixed-overflow") == 0) {
        if (!array_push(a, UINT64_C(0xD5005))) {
            return 1;
        }
        array_free(a);
        return 0;
    }

    if (strcmp(name, "fixed-uaf") == 0) {
        fault_sink = a->data[0];
        array_free(a);
        return 0;
    }

    if (strcmp(name, "fixed-leak") == 0) {
        array_free(a);
        return 0;
    }

    if (strcmp(name, "overflow") == 0) {
        printf("INJECT overflow: write at data[cap], len=%zu cap=%zu\n",
               a->len, a->cap);
        fflush(stdout);
        volatile uint64_t *bad = a->data + a->cap;
        *bad = UINT64_C(0xD5005);
        fault_sink = *bad;
        array_free(a);
        return 0;
    }

    if (strcmp(name, "uaf") == 0) {
        uint64_t *dangling = a->data;
        array_free(a);
        printf("INJECT uaf: read the freed data pointer\n");
        fflush(stdout);
        fault_sink = dangling[0];
        *checksum ^= fault_sink;
        return 0;
    }

    if (strcmp(name, "leak") == 0) {
        printf("INJECT leak: discard the only data pointer without free\n");
        fflush(stdout);
        a->data = NULL;
        return 0;
    }

    fprintf(stderr, "unknown fault: %s\n", name);
    return 2;
}
