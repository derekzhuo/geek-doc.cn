#ifndef VENDOR_ADAPTER_HPP
#define VENDOR_ADAPTER_HPP

#include <cstddef>
#include <memory>

class VendorAdapter {
public:
    VendorAdapter();
    ~VendorAdapter();
    VendorAdapter(VendorAdapter&&) noexcept;
    VendorAdapter& operator=(VendorAdapter&&) noexcept;
    VendorAdapter(const VendorAdapter&) = delete;
    VendorAdapter& operator=(const VendorAdapter&) = delete;

    std::size_t channel_limit() const;

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

#endif
