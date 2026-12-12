// Shared types and header-only template helpers for the DPI runtime layer.
#ifndef DPI_COMMON_HH
#define DPI_COMMON_HH

#include <cstdint>
#include <type_traits>

// Compile-time mixing table instantiated in every TU that includes this
// header, giving the parser a realistic amount of template work.
template <std::uint32_t I>
struct DpiCell {
    static constexpr std::uint64_t v =
        (static_cast<std::uint64_t>(I) * 0x9E3779B97F4A7C15ULL)
        ^ static_cast<std::uint64_t>(I << 13);
};

template <std::uint32_t... Is>
struct DpiBlend;

template <std::uint32_t I, std::uint32_t... Rest>
struct DpiBlend<I, Rest...> {
    static constexpr std::uint64_t value =
        DpiCell<I>::v ^ DpiBlend<Rest...>::value;
};

template <>
struct DpiBlend<> {
    static constexpr std::uint64_t value = 0x12345678ABCDEF01ULL;
};

static_assert(std::is_signed<int>::value, "DPI-C int must be signed 32-bit");

// Fold helper used by several banks, kept out of line on purpose so banks
// share a non-trivial amount of project header surface.
inline std::uint64_t dpi_common_fold(std::uint64_t acc, std::uint32_t x) {
    acc ^= static_cast<std::uint64_t>(x) * 0xBF58476D1CE4E5B9ULL;
    acc = (acc << 31) | (acc >> 33);
    return acc + 0x94D049BB133111EBULL;
}

#endif  // DPI_COMMON_HH
