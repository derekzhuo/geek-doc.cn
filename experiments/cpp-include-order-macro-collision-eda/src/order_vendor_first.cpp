#include "vendor/eda_vendor.hpp"
#include "project/project_config.hpp"

int main() {
    return vendor::channel_limit() == project::channel_limit() ? 0 : 1;
}
