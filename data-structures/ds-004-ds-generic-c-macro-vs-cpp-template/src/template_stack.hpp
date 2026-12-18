#ifndef DS004_TEMPLATE_STACK_HPP
#define DS004_TEMPLATE_STACK_HPP

#include <cstddef>
#include <cstdint>
#include <memory>

#include "stack_types.h"

template <typename T>
class TemplateStack {
public:
    int init();
    void destroy();
    int push(const T &value);
    int pop(T *out);
    size_t size() const;

private:
    using allocator_type = std::allocator<T>;
    using traits_type = std::allocator_traits<allocator_type>;

    int reserve(size_t needed);

    T *values_ = nullptr;
    size_t length_ = 0;
    size_t capacity_ = 0;
    allocator_type allocator_{};
};

#endif
