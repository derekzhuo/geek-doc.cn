#include <stdio.h>
#include <stdlib.h>

int main(void) {
    unsigned char *storage = malloc(64);
    if (storage == NULL) {
        fprintf(stderr, "malloc(64) failed\n");
        return 1;
    }

    storage[0] = 0xA5;
    printf("malloc: requested=64 first_byte=0x%02X\n", storage[0]);
    printf("before free: raw storage is usable, no object constructor ran\n");

    free(storage);
    storage = NULL;
    printf("after free: ownership returned to the allocator\n");
    return 0;
}
