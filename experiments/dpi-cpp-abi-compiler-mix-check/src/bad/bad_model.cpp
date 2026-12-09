#include "dpi_bad.h"

#include <cstdlib>
#include <string>

namespace {
struct BadModel {
    std::string label;
};
}  // namespace

extern "C" void *dpi_bad_create(void) {
    return new BadModel();
}

extern "C" void dpi_bad_destroy(void *handle) {
    delete static_cast<BadModel *>(handle);
}

extern "C" void dpi_bad_set_label(void *handle, const std::string &label) {
    BadModel *m = static_cast<BadModel *>(handle);
    m->label = label;  // 按本 TU 编译时的 std::string 布局解读对面传来的引用
}

extern "C" int dpi_bad_label_len(void *handle) {
    BadModel *m = static_cast<BadModel *>(handle);
    return static_cast<int>(m->label.size());
}

extern "C" const char *dpi_bad_label_cstr(void *handle) {
    BadModel *m = static_cast<BadModel *>(handle);
    return m->label.c_str();
}

void dpi_named_set_label(void *handle, const std::string &label) {
    BadModel *m = static_cast<BadModel *>(handle);
    m->label = label;
}
