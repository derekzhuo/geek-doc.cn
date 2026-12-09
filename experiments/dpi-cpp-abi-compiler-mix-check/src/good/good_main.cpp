#include "dpi_good.h"

#include <cstdio>
#include <cstring>

int main() {
    DpiGoodConfig cfg;
    cfg.mode = 3;
    cfg.width = 64;
    cfg.magic = 0xDEADBEEFCAFEULL;

    DpiGoodModel *m = dpi_good_create(&cfg);
    const char *name = "pod-handle-boundary-ok";
    int rc = dpi_good_set_name(m, name, static_cast<uint32_t>(std::strlen(name)));
    char buf[64] = {0};
    dpi_good_get_name(m, buf, sizeof(buf));

    std::printf("RC=%d MAGIC=0x%llx LEN=%u NAME=%s\n",
                rc, static_cast<unsigned long long>(dpi_good_magic(m)),
                dpi_good_name_len(m), buf);
    dpi_good_destroy(m);
    return 0;
}
