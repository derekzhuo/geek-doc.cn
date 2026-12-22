#include <cstdio>

namespace geo {
namespace math {

int twice(int value)
{
    int result = value * 2;

    std::printf("CPP_TWICE_INT value=%d result=%d\n", value, result);
    return result;
}

double twice(double value)
{
    double result = value * 2.0;

    std::printf("CPP_TWICE_DOUBLE value=%.1f result=%.1f\n", value, result);
    return result;
}

namespace deep {

int triple(int value)
{
    int result = value * 3;

    std::printf("CPP_TRIPLE value=%d result=%d\n", value, result);
    return result;
}

}  // namespace deep
}  // namespace math
}  // namespace geo

int main()
{
    std::setbuf(stdout, nullptr);

    int int_result = geo::math::twice(21);
    double double_result = geo::math::twice(1.5);
    int triple_result = geo::math::deep::triple(5);

    std::printf("CPP_LOCATIONS_DONE int=%d double=%.2f triple=%d\n",
                int_result, double_result, triple_result);
    return int_result == 42 && double_result == 3.0 && triple_result == 15
               ? 0
               : 1;
}
