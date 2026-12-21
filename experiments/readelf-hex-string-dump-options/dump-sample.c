#include <stdio.h>

const char ro_message[] = "ELF-DUMP-RODATA-014";
const char ro_short[] = "hi";
const unsigned char ro_bytes[] = {
    0x01, 0x02, 0x41, 0x42, 0x00, 0x01, 0x43, 0x44, 0x00
};

int initialized_value = 41;
int *relocated_pointer = &initialized_value;
const char *const relocated_string = ro_message + 3;

int main(void)
{
    *relocated_pointer += 1;
    printf("%s value=%d text=%s\n",
           ro_message, initialized_value, relocated_string);
    return 0;
}
