// Second translation unit including the generated header, so a header
// content change invalidates more than one cached object.
#include "checker.hpp"
#include "gen_params.h"

std::int64_t checker_step(std::int64_t acc, int round) {
    acc += static_cast<std::int64_t>(round) * GEN_STEP;
    acc ^= (acc << 7) & 0x5a5a5a5aLL;
    return acc & 0x7fffffffffffffffLL;
}
