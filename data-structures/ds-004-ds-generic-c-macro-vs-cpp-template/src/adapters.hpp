#ifndef DS004_ADAPTERS_HPP
#define DS004_ADAPTERS_HPP

#include <cstddef>
#include <cstdint>

#include "stack_types.h"

#if STACK_IMPL == 1
extern "C" {
#include "macro_stack.h"
}
#elif STACK_IMPL == 2
extern "C" {
#include "void_stack.h"
}
#elif STACK_IMPL == 3
#include "template_stack.hpp"
#else
#error "STACK_IMPL must be 1 (macro), 2 (void), or 3 (template)"
#endif

namespace ds004 {

#if STACK_IMPL == 1

template <typename T>
struct Adapter;

#define DS004_MACRO_ADAPTER(T, prefix)                                        \
    template <>                                                               \
    struct Adapter<T> {                                                       \
        using Stack = prefix##_stack;                                         \
        static int init(Stack *s) { return prefix##_stack_init(s); }          \
        static void destroy(Stack *s) { prefix##_stack_destroy(s); }         \
        static int push(Stack *s, const T &value) {                           \
            return prefix##_stack_push(s, value);                             \
        }                                                                     \
        static int pop(Stack *s, T *out) {                                    \
            return prefix##_stack_pop(s, out);                                 \
        }                                                                     \
        static size_t size(const Stack *s) {                                  \
            return prefix##_stack_size(s);                                    \
        }                                                                     \
    };

DS004_MACRO_ADAPTER(uint64_t, u64)
DS004_MACRO_ADAPTER(uint32_t, u32)
DS004_MACRO_ADAPTER(BigValue, big)

#undef DS004_MACRO_ADAPTER

#elif STACK_IMPL == 2

template <typename T>
struct VoidTraits;

template <>
struct VoidTraits<uint64_t> {
    static void copy(void *dst, const void *src) {
        void_stack_copy_u64(dst, src);
    }
};

template <>
struct VoidTraits<uint32_t> {
    static void copy(void *dst, const void *src) {
        void_stack_copy_u32(dst, src);
    }
};

template <>
struct VoidTraits<BigValue> {
    static void copy(void *dst, const void *src) {
        void_stack_copy_big(dst, src);
    }
};

template <typename T>
struct Adapter {
    using Stack = void_stack;

    static int init(Stack *s) {
        return void_stack_init(s, sizeof(T), &VoidTraits<T>::copy);
    }
    static void destroy(Stack *s) { void_stack_destroy(s); }
    static int push(Stack *s, const T &value) {
        return void_stack_push(s, &value);
    }
    static int pop(Stack *s, T *out) {
        return void_stack_pop(s, out);
    }
    static size_t size(const Stack *s) { return void_stack_size(s); }
};

#elif STACK_IMPL == 3

template <typename T>
struct Adapter {
    using Stack = TemplateStack<T>;

    static int init(Stack *s) { return s->init(); }
    static void destroy(Stack *s) { s->destroy(); }
    static int push(Stack *s, const T &value) { return s->push(value); }
    static int pop(Stack *s, T *out) { return s->pop(out); }
    static size_t size(const Stack *s) { return s->size(); }
};

#endif

inline bool same_value(uint64_t a, uint64_t b) { return a == b; }
inline bool same_value(uint32_t a, uint32_t b) { return a == b; }
inline bool same_value(const BigValue &a, const BigValue &b) {
    return a.a == b.a && a.b == b.b && a.c == b.c;
}

template <typename T>
T make_value(uint64_t x);

template <>
inline uint64_t make_value<uint64_t>(uint64_t x) {
    return x;
}

template <>
inline uint32_t make_value<uint32_t>(uint64_t x) {
    return static_cast<uint32_t>(x ^ (x >> 32));
}

template <>
inline BigValue make_value<BigValue>(uint64_t x) {
    BigValue value{};
    value.a = x;
    value.b = x ^ 0x9e3779b97f4a7c15ULL;
    value.c = x + 0xd1b54a32d192ed03ULL;
    return value;
}

template <typename T>
const char *type_name();

template <>
inline const char *type_name<uint64_t>() {
    return "u64";
}

template <>
inline const char *type_name<uint32_t>() {
    return "u32";
}

template <>
inline const char *type_name<BigValue>() {
    return "big24";
}

}  // namespace ds004

#endif
