// DPI 修复版：先提升到 int32_t 再显式 static_cast 回 uint8_t，
// 位模式保持不变，符号性转换由开发者显式认领，严格警告下零诊断。
#include <stdint.h>

extern "C" int dpi_scale_byte(signed char signed_val) {
    uint8_t u = static_cast<uint8_t>(static_cast<int32_t>(signed_val) & 0xFF);
    int v = u;
    return v * 2;
}
