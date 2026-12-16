#pragma once

#include <cstdint>

struct Record {
    uint32_t id;
    uint32_t data;
    uint32_t payload_a;
    uint32_t payload_b;
};

static_assert(sizeof(Record) == 16, "stimulus records must be exactly 16 bytes");

class RecordGenerator {
public:
    explicit RecordGenerator(uint32_t seed) : state_(seed == 0 ? 0x9e3779b9u : seed) {}

    Record next(uint32_t index) {
        const uint32_t data = xorshift();
        const uint32_t payload_a = xorshift();
        const uint32_t mixed = data ^ rotl(data, 7) ^ (index * 0x85ebca6bu);
        return Record{index, data, payload_a, mixed};
    }

private:
    static uint32_t rotl(uint32_t value, unsigned shift) {
        return (value << shift) | (value >> (32 - shift));
    }

    uint32_t xorshift() {
        uint32_t x = state_;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        state_ = x;
        return x;
    }

    uint32_t state_;
};
