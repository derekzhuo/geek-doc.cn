#include <cstdint>
#include <cstdio>
#include <stdexcept>
#include <vector>

#include "adapters.hpp"

namespace {

using ds004::Adapter;
using ds004::make_value;
using ds004::same_value;
using ds004::type_name;

void require(bool condition, const char *message) {
    if (!condition) throw std::runtime_error(message);
}

uint64_t next_random(uint64_t &state) {
    uint64_t z = (state += 0x9e3779b97f4a7c15ULL);
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
    z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
    return z ^ (z >> 31);
}

template <typename T>
void test_type() {
    using A = Adapter<T>;
    using Stack = typename A::Stack;

    {
        Stack s{};
        T out{};
        require(A::init(&s), "init");
        require(A::size(&s) == 0, "new stack must be empty");
        require(A::pop(&s, &out) == 0, "pop empty must fail");
        A::destroy(&s);
    }

    {
        const uint64_t raw[] = {
            0, 1, UINT64_MAX, 0x8000000000000000ULL,
            0x0123456789abcdefULL, 42,
        };
        Stack s{};
        require(A::init(&s), "init boundary");
        for (uint64_t x : raw) {
            require(A::push(&s, make_value<T>(x)), "push boundary");
        }
        require(A::size(&s) == sizeof(raw) / sizeof(raw[0]), "boundary size");
        for (size_t i = sizeof(raw) / sizeof(raw[0]); i-- > 0;) {
            T out{};
            require(A::pop(&s, &out), "pop boundary");
            require(same_value(out, make_value<T>(raw[i])), "boundary LIFO");
        }
        require(A::size(&s) == 0, "boundary empty");
        T drained_out{};
        require(A::pop(&s, &drained_out) == 0, "pop drained must fail");
        A::destroy(&s);
    }

    {
        Stack s{};
        require(A::init(&s), "init expansion");
        for (uint64_t i = 0; i < 8; ++i) {
            require(A::push(&s, make_value<T>(i)), "fill initial capacity");
        }
        require(A::size(&s) == 8, "full before ninth push");
        require(A::push(&s, make_value<T>(8)), "ninth push triggers growth");
        T out{};
        require(A::pop(&s, &out), "pop ninth");
        require(same_value(out, make_value<T>(8)), "ninth value");
        for (size_t i = 8; i-- > 0;) {
            require(A::pop(&s, &out), "pop initial block");
            require(same_value(out, make_value<T>(i)), "initial block LIFO");
        }

        for (uint64_t i = 0; i < 4096; ++i) {
            require(A::push(&s, make_value<T>(i)), "large push");
        }
        require(A::size(&s) == 4096, "large size");
        for (size_t i = 4096; i-- > 0;) {
            require(A::pop(&s, &out), "large pop");
            require(same_value(out, make_value<T>(i)), "large LIFO");
        }
        require(A::size(&s) == 0, "large drain");
        A::destroy(&s);
    }

    {
        Stack s{};
        std::vector<T> model;
        uint64_t random_state = 0x20261218ULL;
        require(A::init(&s), "init randomized");

        for (size_t step = 0; step < 20000; ++step) {
            const bool do_push = (next_random(random_state) % 100) < 60;
            if (do_push) {
                T value = make_value<T>(next_random(random_state));
                require(A::push(&s, value), "random push");
                model.push_back(value);
            } else {
                T actual{};
                const int status = A::pop(&s, &actual);
                if (model.empty()) {
                    require(status == 0, "random empty pop must fail");
                } else {
                    require(status == 1, "random pop");
                    require(same_value(actual, model.back()), "random LIFO");
                    model.pop_back();
                }
            }
            require(A::size(&s) == model.size(), "random size");
        }

        while (!model.empty()) {
            T actual{};
            require(A::pop(&s, &actual), "final random pop");
            require(same_value(actual, model.back()), "final random value");
            model.pop_back();
        }
        A::destroy(&s);
    }

    std::printf("PASS type=%s cases=empty,boundary,expand,randomized steps=20000\n",
                type_name<T>());
}

}  // namespace

int main() {
    try {
        test_type<uint64_t>();
#if STACK_TYPE_COUNT >= 3
        test_type<uint32_t>();
        test_type<BigValue>();
#endif
    } catch (const std::exception &error) {
        std::fprintf(stderr, "FAIL %s\n", error.what());
        return 1;
    }
    std::puts("PASS all correctness cases");
    return 0;
}
