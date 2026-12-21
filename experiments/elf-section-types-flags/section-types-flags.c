#include <stdio.h>

#define BSS_BYTES (256 * 1024)

const unsigned long ro_constant = 0x454c465345435431UL;
int initialized_data = 41;
unsigned char large_bss[BSS_BYTES];

__attribute__((noinline)) int increment(int value)
{
    return value + 1;
}

int main(void)
{
    int value = increment(initialized_data);

    large_bss[0] = (unsigned char)value;
    large_bss[BSS_BYTES - 1] = (unsigned char)(value + 1);

    printf("value=%d bss0=%u bsslast=%u constant=%lx\n",
           value, large_bss[0], large_bss[BSS_BYTES - 1], ro_constant);
    return 0;
}
