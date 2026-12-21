#include <stdio.h>

#define BSS_SIZE 65536

const unsigned long ro_constant = 0x454c464d41503031UL;
int initialized_data = 41;
unsigned char uninitialized_buffer[BSS_SIZE];

__attribute__((noinline)) int mapping_demo_add(int value)
{
    return value + 1;
}

int main(void)
{
    int value = mapping_demo_add(initialized_data);

    uninitialized_buffer[0] = (unsigned char)value;
    uninitialized_buffer[BSS_SIZE - 1] = (unsigned char)(value + 1);

    printf("value=%d first=%u last=%u constant=%lx\n",
           value,
           uninitialized_buffer[0],
           uninitialized_buffer[BSS_SIZE - 1],
           ro_constant);
    return 0;
}
