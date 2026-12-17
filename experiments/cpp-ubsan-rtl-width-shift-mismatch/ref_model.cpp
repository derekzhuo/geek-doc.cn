#include <cstdint>
#include <iomanip>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>

namespace {

constexpr int SHL = 0;
constexpr int LSR = 1;
constexpr int ASR = 2;

std::uint8_t naive_shift(int op, std::uint8_t value, unsigned count) {
    int widened = value;
    int result = 0;
    if (op == SHL) {
        result = widened << count;
    } else if (op == LSR) {
        result = widened >> count;
    } else if (op == ASR) {
        result = widened >> count;
    } else {
        throw std::invalid_argument("unknown op");
    }
    return static_cast<std::uint8_t>(result);
}

std::uint8_t fixed_shift(int op, std::uint8_t value, unsigned count) {
    if (op != SHL && op != LSR && op != ASR) {
        throw std::invalid_argument("unknown op");
    }

    if (count >= 8) {
        if (op == ASR && (value & 0x80u) != 0) {
            return 0xffu;
        }
        return 0x00u;
    }

    if (op == SHL) {
        return static_cast<std::uint8_t>((std::uint32_t{value} << count) & 0xffu);
    }
    if (op == LSR) {
        return static_cast<std::uint8_t>(value >> count);
    }

    std::uint32_t result = value >> count;
    if (count > 0 && (value & 0x80u) != 0) {
        const std::uint32_t mask = ((std::uint32_t{1} << count) - 1u) << (8 - count);
        result |= mask;
    }
    return static_cast<std::uint8_t>(result);
}

}  // namespace

int main(int argc, char **argv) {
    if (argc != 3) {
        std::cerr << "usage: ref_model naive|fixed vectors.txt\n";
        return 2;
    }

    const std::string model = argv[1];
    if (model != "naive" && model != "fixed") {
        std::cerr << "unknown model: " << model << '\n';
        return 2;
    }

    std::ifstream input(argv[2]);
    if (!input) {
        std::cerr << "cannot open " << argv[2] << '\n';
        return 2;
    }

    int op = 0;
    std::uint32_t value = 0;
    unsigned count = 0;
    std::size_t cases = 0;
    while (input >> op >> std::hex >> value >> std::dec >> count) {
        const auto input8 = static_cast<std::uint8_t>(value);
        const std::uint8_t result = model == "naive"
            ? naive_shift(op, input8, count)
            : fixed_shift(op, input8, count);
        std::cout << "CASE " << op << ' '
                  << std::hex << std::setfill('0') << std::setw(2) << value << ' '
                  << std::dec << count << ' '
                  << std::hex << std::setw(2) << static_cast<unsigned>(result) << '\n';
        ++cases;
    }

    if (cases == 0 || !input.eof()) {
        std::cerr << "invalid vector file\n";
        return 2;
    }
    return 0;
}
