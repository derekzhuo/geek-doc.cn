#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

static unsigned char packet[16] = {
    0x78, 0x56, 0x34, 0x12,
    0xef, 0xbe, 0xad, 0xde,
    0x47, 0x44, 0x42, 0x00,
    0x41, 0x00, 0x42, 0x00,
};

static const char text_pool[12] = {
    'G', 'D', 'B', '\0',
    'A', '\0', 'm', 'e',
    'm', '\0', 'X', '\0',
};

static uint32_t words[2] = {
    UINT32_C(0x12345678),
    UINT32_C(0xdeadbeef),
};

static float one = 1.0f;
static double pi = 3.141592653589793;

static uint32_t checksum(const unsigned char *data, size_t length)
{
    uint32_t sum = 0;
    size_t i;

    for (i = 0; i < length; ++i) {
        sum = (sum << 1) ^ data[i];
    }
    return sum;
}

int main(void)
{
    int number = 42;
    int *pointer = &number;
    uint32_t result = checksum(packet, 8);

    (void)one;
    (void)pi;
    setbuf(stdout, NULL);
    printf("EXAMINE_RESULT number=%d pointed=%d result=0x%08x "
           "text=%s second=%s\n",
           number, *pointer, result, text_pool, text_pool + 4);
    return number == 42 && *pointer == 42 && words[0] == UINT32_C(0x12345678) &&
                   words[1] == UINT32_C(0xdeadbeef) && text_pool[3] == '\0' &&
                   result != 0
               ? 0
               : 1;
}
