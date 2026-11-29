#include "vendor/eda_vendor.hpp"

int vendor_before_undef = vendor::channel_limit();

#undef EDA_MAX_CHANNELS
#include "project/project_config.hpp"

int project_after_undef = project::channel_limit();
