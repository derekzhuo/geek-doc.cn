#ifndef EDA_VENDOR_HPP
#define EDA_VENDOR_HPP

#define EDA_VENDOR_HEADER_INCLUDED 1
#define EDA_MAX_CHANNELS 16

namespace vendor {
inline int channel_limit() {
    return EDA_MAX_CHANNELS;
}
}

#endif
