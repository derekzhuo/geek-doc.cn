// Bank 2: stream formatting workload, reached from the RTL ALU.
#include "dpi_bank2.hh"
#include "dpi_common.hh"

#include <iomanip>
#include <sstream>
#include <string>

extern "C" int dpi_bank2_clip(int a, int lim) {
    if (a > lim) return lim;
    if (a < -lim) return -lim;
    return a;
}

int dpi_bank2_format_len(int x) {
    std::ostringstream oss;
    oss << std::hex << std::setw(12) << std::setfill('0') << x;
    std::string rendered = oss.str();
    return static_cast<int>(rendered.size());
}
