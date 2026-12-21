#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <type_traits>

#include "layouts.h"

template <typename T>
void check_layout(const char *name) {
    static_assert(std::is_standard_layout<T>::value, "standard layout required");
    static_assert(std::is_trivially_copyable<T>::value, "trivial copy required");

    if (sizeof(T) % alignof(T) != 0) {
        std::cerr << name << ": sizeof is not a multiple of alignof\n";
        std::exit(1);
    }
    if (offsetof(T, timestamp) % alignof(uint64_t) != 0 ||
        offsetof(T, reading) % alignof(uint64_t) != 0 ||
        offsetof(T, status) % alignof(uint32_t) != 0 ||
        offsetof(T, flags) % alignof(uint16_t) != 0 ||
        offsetof(T, kind) % alignof(uint8_t) != 0) {
        std::cerr << name << ": misaligned field offset\n";
        std::exit(1);
    }

    T item{};
    item.timestamp = 0x1122334455667788ULL;
    item.reading = 0x8877665544332211ULL;
    item.status = 0xdeadbeefU;
    item.flags = 0xa55aU;
    item.kind = 0x5cU;

    if (item.timestamp != 0x1122334455667788ULL ||
        item.reading != 0x8877665544332211ULL ||
        item.status != 0xdeadbeefU || item.flags != 0xa55aU ||
        item.kind != 0x5cU) {
        std::cerr << name << ": field value changed\n";
        std::exit(1);
    }

    T pair[2]{};
    const auto *first = reinterpret_cast<const unsigned char *>(&pair[0]);
    const auto *second = reinterpret_cast<const unsigned char *>(&pair[1]);
    if (static_cast<size_t>(second - first) != sizeof(T)) {
        std::cerr << name << ": unexpected array stride\n";
        std::exit(1);
    }
}

int main() {
    check_layout<Ordered>("Ordered");
    check_layout<Interleaved>("Interleaved");
    check_layout<Scattered>("Scattered");
    std::cout << "TEST PASS: alignment, field preservation and array stride\n";
    return 0;
}
