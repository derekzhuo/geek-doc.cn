#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

struct Mixed {
    uint8_t tag;
    uint64_t id;
    uint32_t count;
    uint8_t flag;
};

struct Reordered {
    uint64_t id;
    uint32_t count;
    uint8_t tag;
    uint8_t flag;
};

struct Packed {
    uint8_t tag;
    uint32_t count;
} __attribute__((packed));

#define PRINT_STRUCT(T)                                                        \
    printf("%-10s sizeof=%2zu align=%2zu\n", #T, sizeof(T), _Alignof(T))

#define PRINT_MEMBER(T, member)                                                 \
    printf("  %-6s offset=%2zu size=%2zu\n", #member, offsetof(T, member),     \
           sizeof(((T *)0)->member))

int main(void) {
    PRINT_STRUCT(struct Mixed);
    PRINT_MEMBER(struct Mixed, tag);
    PRINT_MEMBER(struct Mixed, id);
    PRINT_MEMBER(struct Mixed, count);
    PRINT_MEMBER(struct Mixed, flag);

    PRINT_STRUCT(struct Reordered);
    PRINT_MEMBER(struct Reordered, id);
    PRINT_MEMBER(struct Reordered, count);
    PRINT_MEMBER(struct Reordered, tag);
    PRINT_MEMBER(struct Reordered, flag);

    PRINT_STRUCT(struct Packed);
    PRINT_MEMBER(struct Packed, tag);
    PRINT_MEMBER(struct Packed, count);

    printf("array[1000] Mixed=%zu Reordered=%zu Packed=%zu\n",
           sizeof(struct Mixed[1000]), sizeof(struct Reordered[1000]),
           sizeof(struct Packed[1000]));
    return 0;
}
