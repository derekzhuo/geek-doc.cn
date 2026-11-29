#include "project/project_config.hpp"
#include "vendor/eda_vendor.hpp"

int main() {
    return vendor::channel_limit() == project::channel_limit() ? 0 : 1;
}
