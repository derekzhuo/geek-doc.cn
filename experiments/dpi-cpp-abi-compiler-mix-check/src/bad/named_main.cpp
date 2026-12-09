#include "dpi_bad.h"

#include <string>

int main() {
    void *handle = dpi_bad_create();
    std::string label = "named-linkage-probe";
    dpi_named_set_label(handle, label);  // C++ 语言链接，ABI 不符应在链接期失败
    dpi_bad_destroy(handle);
    return 0;
}
