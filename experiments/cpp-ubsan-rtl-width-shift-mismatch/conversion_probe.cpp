#include <cstdint>
#include <cstdio>

int main() {
    const std::uint8_t bits = 0x80;
    const int native = static_cast<std::int8_t>(bits);
    const int explicit_signed = (bits & 0x80u) != 0
        ? static_cast<int>(bits) - 256
        : static_cast<int>(bits);
    std::printf("CONVERSION bits=0x80 native_int8=%d explicit_signed=%d\n",
                native, explicit_signed);
    return explicit_signed == -128 ? 0 : 1;
}
