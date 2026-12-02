// DPI implementation. Including the generated header is the whole point:
// the compile must rebuild whenever Verilator regenerates it.
#include "Vdut__Dpi.h"
#include "svdpi.h"

#include <cstdint>

extern "C" int dpi_add32(int a, int b) {
    return a + b;
}
