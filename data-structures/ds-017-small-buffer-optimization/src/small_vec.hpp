#ifndef DS017_SMALL_VEC_HPP
#define DS017_SMALL_VEC_HPP

#include <cstddef>
#include <cstdint>
#include <new>
#include <utility>

namespace ds017 {

// Global heap allocation counters maintained by the explicit instantiation unit.
extern unsigned long long heap_alloc_calls;
extern unsigned long long heap_free_calls;

void reset_heap_counters() noexcept;

template <class T, std::size_t N>
struct inline_storage {
    alignas(T) unsigned char bytes[N * sizeof(T)];

    T* ptr() noexcept { return reinterpret_cast<T*>(bytes); }
    const T* ptr() const noexcept { return reinterpret_cast<const T*>(bytes); }
};

template <class T>
struct inline_storage<T, 0> {
    T* ptr() noexcept { return nullptr; }
    const T* ptr() const noexcept { return nullptr; }
};

// Small vector with N inline slots. N == 0 is the pure heap baseline: every
// first push allocates, and every growth doubles capacity.
template <class T, std::size_t N>
class SmallVec : private inline_storage<T, N> {
public:
    using value_type = T;
    static constexpr std::size_t inline_capacity = N;

    SmallVec() noexcept : data_(base_ptr()), size_(0), cap_(N) {}
    ~SmallVec() { release(); }

    SmallVec(const SmallVec& other) : data_(base_ptr()), size_(0), cap_(N) {
        for (std::size_t i = 0; i < other.size_; ++i) {
            push_back(other.data_[i]);
        }
    }

    SmallVec& operator=(const SmallVec& other) {
        if (this != &other) {
            clear();
            for (std::size_t i = 0; i < other.size_; ++i) {
                push_back(other.data_[i]);
            }
        }
        return *this;
    }

    SmallVec(SmallVec&& other) noexcept : data_(base_ptr()), size_(0), cap_(N) {
        move_from(other);
    }

    SmallVec& operator=(SmallVec&& other) noexcept {
        if (this != &other) {
            release();
            move_from(other);
        }
        return *this;
    }

    void push_back(const T& value) {
        if (size_ == cap_) grow();
        ::new (static_cast<void*>(data_ + size_)) T(value);
        ++size_;
    }

    void push_back(T&& value) {
        if (size_ == cap_) grow();
        ::new (static_cast<void*>(data_ + size_)) T(std::move(value));
        ++size_;
    }

    void clear() noexcept { destroy_elements(); }

    std::size_t size() const noexcept { return size_; }
    std::size_t capacity() const noexcept { return cap_; }
    bool empty() const noexcept { return size_ == 0; }
    bool uses_inline_storage() const noexcept { return N > 0 && data_ == base_ptr(); }

    T* data() noexcept { return data_; }
    const T* data() const noexcept { return data_; }

    T& operator[](std::size_t i) noexcept { return data_[i]; }
    const T& operator[](std::size_t i) const noexcept { return data_[i]; }

private:
    T* base_ptr() noexcept { return inline_storage<T, N>::ptr(); }
    const T* base_ptr() const noexcept { return inline_storage<T, N>::ptr(); }

    void grow() {
        const std::size_t old_size = size_;
        const std::size_t new_cap = cap_ == 0 ? 1 : cap_ * 2;
        T* new_data = static_cast<T*>(::operator new(new_cap * sizeof(T)));
        ++heap_alloc_calls;
        for (std::size_t i = 0; i < old_size; ++i) {
            ::new (static_cast<void*>(new_data + i)) T(std::move(data_[i]));
            data_[i].~T();
        }
        if (data_ != base_ptr()) {
            ::operator delete(data_);
            ++heap_free_calls;
        }
        data_ = new_data;
        cap_ = new_cap;
        size_ = old_size;
    }

    void destroy_elements() noexcept {
        for (std::size_t i = 0; i < size_; ++i) {
            data_[i].~T();
        }
        size_ = 0;
    }

    void release() noexcept {
        destroy_elements();
        if (data_ != base_ptr()) {
            ::operator delete(data_);
            ++heap_free_calls;
            data_ = base_ptr();
        }
        cap_ = N;
    }

    void move_from(SmallVec& other) noexcept {
        if (other.data_ != other.base_ptr()) {
            data_ = other.data_;
            size_ = other.size_;
            cap_ = other.cap_;
            other.data_ = other.base_ptr();
            other.size_ = 0;
            other.cap_ = N;
            return;
        }
        for (std::size_t i = 0; i < other.size_; ++i) {
            push_back(std::move(other.data_[i]));
            other.data_[i].~T();
        }
        other.size_ = 0;
    }

    T* data_;
    std::size_t size_;
    std::size_t cap_;
};

extern template class SmallVec<std::uint64_t, 0>;
extern template class SmallVec<std::uint64_t, 2>;
extern template class SmallVec<std::uint64_t, 4>;
extern template class SmallVec<std::uint64_t, 8>;
extern template class SmallVec<std::uint64_t, 16>;

}  // namespace ds017

#endif  // DS017_SMALL_VEC_HPP
