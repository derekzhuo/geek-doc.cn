#include <stdio.h>

int sample_value = 40;

int add_one(int x)
{
    return x + 1;
}

int main(void)
{
    sample_value = add_one(sample_value);
    printf("sample_value=%d\n", sample_value);
    return 0;
}
