#include "array.h"

#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond);  \
            return 1;                                                          \
        }                                                                      \
    } while (0)

int main(void) {
    DArray a;
    array_init(&a);
    CHECK(a.data == NULL && a.len == 0 && a.cap == 0);
    CHECK(array_pop(&a, &(uint64_t){0}) == 0);
    CHECK(array_reserve(&a, SIZE_MAX) == 0);
    array_free(&a);

    for (uint64_t i = 0; i < 10000; ++i) {
        CHECK(array_push(&a, i * 3 + 1));
        CHECK(a.len == (size_t)i + 1);
    }
    CHECK(a.len == 10000);
    CHECK(a.cap >= 10000);
    for (size_t i = 0; i < 10000; ++i) {
        CHECK(array_get(&a, i) == (uint64_t)i * 3 + 1);
    }

    for (size_t i = 10000; i > 0; --i) {
        uint64_t value = 0;
        CHECK(array_pop(&a, &value));
        CHECK(value == (uint64_t)(i - 1) * 3 + 1);
    }
    CHECK(a.len == 0);
    CHECK(array_pop(&a, &(uint64_t){0}) == 0);

    CHECK(array_push(&a, UINT64_MAX));
    CHECK(array_get(&a, 0) == UINT64_MAX);
    array_free(&a);
    CHECK(a.data == NULL && a.len == 0 && a.cap == 0);

    puts("PASS array init/growth/index/pop/overflow-guard/free: 10000 elements");
    return 0;
}
