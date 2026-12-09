#include "dpi_bad.h"

#include <cstdio>
#include <string>

int main() {
    void *handle = dpi_bad_create();
    // 27 个字符，超过两种 std::string 的 SSO/本地缓冲容量，必然走堆分配
    std::string label = "dpi-abi-mix-label-0123456789-AB";
    std::printf("MAIN input size=%zu data=%s\n", label.size(), label.c_str());

    dpi_bad_set_label(handle, label);

    std::printf("MAIN lib reports len=%d cstr=%s\n",
                dpi_bad_label_len(handle), dpi_bad_label_cstr(handle));
    dpi_bad_destroy(handle);
    return 0;
}
