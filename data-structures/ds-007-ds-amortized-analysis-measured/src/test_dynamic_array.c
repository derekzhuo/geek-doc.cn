#include "dynamic_array.h"

#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(condition)                                                       \
    do {                                                                       \
        if (!(condition)) {                                                    \
            fprintf(stderr, "FAIL line=%d condition=%s\n", __LINE__, #condition); \
            return 1;                                                          \
        }                                                                      \
    } while (0)

static uint64_t value_at(size_t i) {
    return UINT64_C(0x9e3779b97f4a7c15) ^ (UINT64_C(0x100000001b3) * (i + 1));
}

static int verify_values(const uint64_array *a, size_t n) {
    size_t i;
    CHECK(a->len == n);
    for (i = 0; i < n; ++i) {
        if (a->data[i] != value_at(i)) {
            fprintf(stderr, "FAIL value index=%zu got=%" PRIu64 " expected=%" PRIu64 "\n",
                    i, a->data[i], value_at(i));
            return 0;
        }
    }
    return 1;
}

int main(void) {
    uint64_array a;
    push_event event;
    size_t i;
    const size_t n = 1000;

    CHECK(array_init(&a, 8));
    CHECK(a.cap == 8 && a.len == 0);

    for (i = 0; i < 8; ++i) {
        CHECK(array_push(&a, value_at(i), &event));
        CHECK(!event.expanded && event.moved == 0);
    }
    CHECK(array_push(&a, value_at(8), &event));
    CHECK(event.expanded);
    CHECK(event.old_capacity == 8 && event.new_capacity == 16);
    CHECK(event.moved == 8 && a.cap == 16 && a.len == 9);
    array_free(&a);

    CHECK(array_init(&a, 8));
    for (i = 0; i < n; ++i) {
        CHECK(array_push(&a, value_at(i), NULL));
    }
    CHECK(verify_values(&a, n));
    CHECK(a.cap == 1024);
    CHECK(a.expansions == 7);
    CHECK(a.total_moved == 1016);
    array_free(&a);

    CHECK(array_init(&a, 0));
    for (i = 0; i < 100; ++i) {
        CHECK(array_push(&a, value_at(i), &event));
        if (i == 0) {
            CHECK(event.expanded && event.moved == 0 && event.new_capacity == 8);
        }
    }
    CHECK(verify_values(&a, 100));
    CHECK(a.cap == 128);
    CHECK(a.total_moved == 120);
    array_free(&a);

    printf("PASS dynamic_array cases=empty,first_push,boundary,expand,values,total_moved n=%zu\n", n);
    return 0;
}
