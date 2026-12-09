#include "dpi_good.h"

#include <cstring>
#include <string>

/* 库内部可以自由使用 std::string，只要它不越过 extern "C" 边界。 */
struct DpiGoodModel {
    std::string name;
    DpiGoodConfig cfg;
};

extern "C" DpiGoodModel *dpi_good_create(const DpiGoodConfig *cfg) {
    auto *m = new DpiGoodModel();
    if (cfg != nullptr) {
        m->cfg = *cfg;  // POD 按位拷贝，两侧布局一致
    }
    return m;
}

extern "C" void dpi_good_destroy(DpiGoodModel *model) {
    delete model;
}

extern "C" int dpi_good_set_name(DpiGoodModel *model, const char *name, uint32_t len) {
    if (model == nullptr || (name == nullptr && len != 0)) {
        return -1;
    }
    model->name.assign(name, len);  // 显式长度，不依赖结尾 '\0'
    return 0;
}

extern "C" uint32_t dpi_good_name_len(const DpiGoodModel *model) {
    return model == nullptr ? 0u : static_cast<uint32_t>(model->name.size());
}

extern "C" int dpi_good_get_name(const DpiGoodModel *model, char *buf, uint32_t cap) {
    if (model == nullptr || buf == nullptr || cap == 0) {
        return -1;
    }
    uint32_t n = model->name.size();
    uint32_t put = n + 1 > cap ? cap - 1 : n;
    std::memcpy(buf, model->name.data(), put);
    buf[put] = '\0';
    return static_cast<int>(put);
}

extern "C" uint64_t dpi_good_magic(const DpiGoodModel *model) {
    return model == nullptr ? 0ULL : model->cfg.magic;
}
