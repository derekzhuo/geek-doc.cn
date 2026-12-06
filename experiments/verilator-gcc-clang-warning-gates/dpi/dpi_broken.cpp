// DPI 问题版：SV 的 byte 是有符号 8 位，Verilator 按 signed char 传入；
// 这里把有符号值隐式落到无符号 unsigned char，改变符号性。
#include <stdint.h>

extern "C" int dpi_scale_byte(signed char signed_val) {
    unsigned char u = signed_val;  // 问题③：signed -> unsigned 隐式转换，命中 -Wsign-conversion
    int v = u;
    return v * 2;
}
