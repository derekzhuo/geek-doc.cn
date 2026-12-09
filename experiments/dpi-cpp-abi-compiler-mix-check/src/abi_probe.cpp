#include <cstdio>

int main() {
#ifdef _GLIBCXX_USE_CXX11_ABI
    std::printf("CXX11_ABI=%d\n", static_cast<int>(_GLIBCXX_USE_CXX11_ABI));
#else
    std::printf("CXX11_ABI=undefined\n");
#endif
#if defined(__clang__)
    std::printf("COMPILER=clang %d.%d\n", __clang_major__, __clang_minor__);
#elif defined(__GNUC__)
    std::printf("COMPILER=gcc %d.%d.%d\n",
                __GNUC__, __GNUC_MINOR__, __GNUC_PATCHLEVEL__);
#else
    std::printf("COMPILER=unknown\n");
#endif
    return 0;
}
