#ifndef DPI_GOOD_H
#define DPI_GOOD_H

#include <stdint.h>

/*
 * 好例头文件：extern "C" 边界只出现 POD、定宽整数、不透明句柄与
 * 带显式长度的 const char*，任何 C++ 标准库类型都不越过这条边界。
 */
#ifdef __cplusplus
extern "C" {
#endif

typedef struct DpiGoodModel DpiGoodModel;  // 不透明句柄，消费侧拿不到定义

typedef struct {
    uint32_t mode;
    uint32_t width;
    uint64_t magic;
} DpiGoodConfig;  // 全 POD，布局只取决于 C ABI 与定宽类型

DpiGoodModel *dpi_good_create(const DpiGoodConfig *cfg);
void          dpi_good_destroy(DpiGoodModel *model);
int           dpi_good_set_name(DpiGoodModel *model, const char *name, uint32_t len);
uint32_t      dpi_good_name_len(const DpiGoodModel *model);
int           dpi_good_get_name(const DpiGoodModel *model, char *buf, uint32_t cap);
uint64_t      dpi_good_magic(const DpiGoodModel *model);

#ifdef __cplusplus
}
#endif

#endif
