#include "vendor_adapter.hpp"

#include "vendor/eda_vendor.hpp"

struct VendorAdapter::Impl {
    std::size_t channel_limit() const {
        return static_cast<std::size_t>(vendor::channel_limit());
    }
};

VendorAdapter::VendorAdapter() : impl_(std::make_unique<Impl>()) {}
VendorAdapter::~VendorAdapter() = default;
VendorAdapter::VendorAdapter(VendorAdapter&&) noexcept = default;
VendorAdapter& VendorAdapter::operator=(VendorAdapter&&) noexcept = default;

std::size_t VendorAdapter::channel_limit() const {
    return impl_->channel_limit();
}
