#ifndef DS004_TEMPLATE_STACK_IMPL_HPP
#define DS004_TEMPLATE_STACK_IMPL_HPP

#include "template_stack.hpp"

#include <new>
#include <utility>

template <typename T>
int TemplateStack<T>::init() {
    values_ = nullptr;
    length_ = 0;
    capacity_ = 0;
    return 1;
}

template <typename T>
void TemplateStack<T>::destroy() {
    if (values_ != nullptr) {
        for (size_t i = 0; i < length_; ++i) {
            traits_type::destroy(allocator_, values_ + i);
        }
        allocator_.deallocate(values_, capacity_);
    }
    values_ = nullptr;
    length_ = 0;
    capacity_ = 0;
}

template <typename T>
int TemplateStack<T>::push(const T &value) {
    if (length_ == capacity_ && !reserve(length_ + 1)) return 0;
    traits_type::construct(allocator_, values_ + length_, value);
    ++length_;
    return 1;
}

template <typename T>
int TemplateStack<T>::pop(T *out) {
    if (length_ == 0 || out == nullptr) return 0;
    *out = values_[length_ - 1];
    traits_type::destroy(allocator_, values_ + length_ - 1);
    --length_;
    return 1;
}

template <typename T>
size_t TemplateStack<T>::size() const {
    return length_;
}

template <typename T>
int TemplateStack<T>::reserve(size_t needed) {
    size_t new_capacity = capacity_ == 0 ? 8 : capacity_;
    while (new_capacity < needed) {
        if (new_capacity > static_cast<size_t>(-1) / 2) return 0;
        new_capacity *= 2;
    }
    if (new_capacity > static_cast<size_t>(-1) / sizeof(T)) return 0;

    T *fresh = nullptr;
    try {
        fresh = allocator_.allocate(new_capacity);
    } catch (const std::bad_alloc &) {
        return 0;
    }

    size_t constructed = 0;
    try {
        for (; constructed < length_; ++constructed) {
            traits_type::construct(
                allocator_, fresh + constructed,
                std::move(values_[constructed]));
        }
    } catch (...) {
        for (size_t i = 0; i < constructed; ++i) {
            traits_type::destroy(allocator_, fresh + i);
        }
        allocator_.deallocate(fresh, new_capacity);
        throw;
    }

    for (size_t i = 0; i < length_; ++i) {
        traits_type::destroy(allocator_, values_ + i);
    }
    if (values_ != nullptr) allocator_.deallocate(values_, capacity_);
    values_ = fresh;
    capacity_ = new_capacity;
    return 1;
}

#endif
