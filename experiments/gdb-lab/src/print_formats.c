#include <stdint.h>
#include <stdio.h>

int main(void)
{
    int number = 42;
    int negative = -1;
    uint32_t word = UINT32_C(0x3f800001);
    double pi = 3.141592653589793;
    char letter = 'A';
    const char *text = "GDB";
    int *pointer = &number;

    setbuf(stdout, NULL);
    printf("FORMAT_RESULT number=%d negative=%d word=0x%08x pi=%.17g "
           "letter=%d text=%s pointed=%d\n",
           number, negative, word, pi, letter, text, *pointer);
    return number == 42 && negative == -1 && word == UINT32_C(0x3f800001) &&
                   letter == 'A' && text[0] == 'G' && *pointer == 42
               ? 0
               : 1;
}
