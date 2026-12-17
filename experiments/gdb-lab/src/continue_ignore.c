#include <stdio.h>

static int process_item(int i)
{
    int value = i * 10;

    printf("HIT_EVENT i=%d value=%d\n", i, value);
    printf("HIT_OTHER i=%d\n", i);
    return value;
}

int main(void)
{
    int total = 0;

    setbuf(stdout, NULL);
    for (int i = 0; i < 8; ++i) {
        total += process_item(i);
    }
    printf("IGNORE_DONE count=8 total=%d\n", total);
    return total == 280 ? 0 : 1;
}
