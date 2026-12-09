#ifndef DPI_BAD_H
#define DPI_BAD_H

#include <string>

/*
 * 坏例头文件：extern "C" 边界里夹带 std::string。
 * C 语言链接会压掉名字改编，链接器看不到两侧标准库 ABI 的差异，
 * 一旦两侧 _GLIBCXX_USE_CXX11_ABI 取值不同，问题只能留到运行期暴露。
 */
#ifdef __cplusplus
extern "C" {
#endif

void *dpi_bad_create(void);
void  dpi_bad_destroy(void *handle);
void  dpi_bad_set_label(void *handle, const std::string &label);
int   dpi_bad_label_len(void *handle);
const char *dpi_bad_label_cstr(void *handle);

#ifdef __cplusplus
}
#endif

/* 对照函数：同样传 std::string，但保持 C++ 语言链接，名字会被改编，
 * ABI 不一致时链接期就应当报 undefined reference。 */
void dpi_named_set_label(void *handle, const std::string &label);

#endif
