#include "small_vec.hpp"

namespace ds017 {

unsigned long long heap_alloc_calls = 0;
unsigned long long heap_free_calls = 0;

void reset_heap_counters() noexcept {
    heap_alloc_calls = 0;
    heap_free_calls = 0;
}

template class SmallVec<std::uint64_t, 0>;
template class SmallVec<std::uint64_t, 2>;
template class SmallVec<std::uint64_t, 4>;
template class SmallVec<std::uint64_t, 8>;
template class SmallVec<std::uint64_t, 16>;

}  // namespace ds017
