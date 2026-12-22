#include <cstdio>

namespace alpha {

int compute(int x)
{
    return x + 1;
}

double compute(double x)
{
    return x * 2.0;
}

namespace detail {

int compute(int x, int y)
{
    return x * y;
}

int compute_plain(int x)
{
    return x - 1;
}

}  // namespace detail
}  // namespace alpha

namespace beta {

int compute(int x)
{
    return x + 100;
}

int helper(int x)
{
    return x + 200;
}

}  // namespace beta

struct Worker {
    int run(int x)
    {
        return x + 300;
    }

    int run(int x, int y)
    {
        return x + y + 400;
    }

    static int stop(int x)
    {
        return x + 500;
    }
};

int recompute(int x)
{
    return x + 600;
}

int precompute_fast(int x)
{
    return x + 700;
}

int main()
{
    int total = 0;
    total += alpha::compute(1);
    total += static_cast<int>(alpha::compute(1.5));
    total += alpha::detail::compute(2, 3);
    total += alpha::detail::compute_plain(4);
    total += beta::compute(5);
    total += beta::helper(6);
    Worker worker;
    total += worker.run(7);
    total += worker.run(8, 9);
    total += Worker::stop(10);
    total += recompute(11);
    total += precompute_fast(12);
    std::printf("RBREAK_CPP_TOTAL=%d\n", total);
    return 0;
}
