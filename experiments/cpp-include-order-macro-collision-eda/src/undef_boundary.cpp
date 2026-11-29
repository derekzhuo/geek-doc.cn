#include <iostream>

#include "vendor/eda_vendor.hpp"
#undef EDA_MAX_CHANNELS
#include "project/project_config.hpp"

int main() {
    std::cout << "vendor_limit=" << vendor::channel_limit()
              << " project_limit=" << project::channel_limit() << '\n';
    return vendor::channel_limit() == 16 && project::channel_limit() == 8 ? 0 : 1;
}
