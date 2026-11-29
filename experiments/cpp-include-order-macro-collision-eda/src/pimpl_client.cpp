#include <iostream>

#include "vendor_adapter.hpp"
#include "project/project_config.hpp"

#ifdef EDA_VENDOR_HEADER_INCLUDED
#error "vendor header leaked through the adapter interface"
#endif

int main() {
    VendorAdapter adapter;
    const auto adapter_limit = adapter.channel_limit();
    const auto project_limit = static_cast<std::size_t>(project::channel_limit());
    std::cout << "adapter_limit=" << adapter_limit
              << " project_limit=" << project_limit
              << " vendor_header_leaked=0\n";
    return adapter_limit == 16 && project_limit == 8 ? 0 : 1;
}
