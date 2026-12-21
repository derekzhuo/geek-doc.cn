#include <stdio.h>
#include <stdlib.h>

static int checks;
static int failures;

#define CHECK(condition)                                                        \
    do {                                                                        \
        ++checks;                                                               \
        if (!(condition)) {                                                     \
            ++failures;                                                         \
            fprintf(stderr, "FAIL line=%d: %s\n", __LINE__, #condition);        \
        }                                                                       \
    } while (0)

/* The caller transfers ownership of storage to this function. */
static void consume_and_free(unsigned char *storage) {
    CHECK(storage != NULL);
    printf("owner function: using first_byte=0x%02X, then free\n", storage[0]);
    free(storage);
}

int main(void) {
    unsigned char *storage = malloc(64);
    CHECK(storage != NULL);
    if (storage == NULL) {
        return 1;
    }

    storage[0] = 0xA5;
    CHECK(storage[0] == 0xA5);
    printf("malloc: 64 bytes are usable; first_byte=0x%02X\n", storage[0]);

    consume_and_free(storage);
    storage = NULL;
    CHECK(storage == NULL);
    printf("after free: old allocation is no longer accessed; pointer set to NULL\n");
    printf("CHECKS malloc assertions=%d failed=%d\n", checks, failures);
    return failures == 0 ? 0 : 1;
}
