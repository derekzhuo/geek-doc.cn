#define SAMPLE_SCALE 3
#define SAMPLE_LABEL "debug-inventory"
#define SAMPLE_ADD(a, b) ((a) + (b))

extern int printf(const char *format, ...);

static int adjust(int value)
{
    int doubled = value * 2;

    if (doubled > 10) {
        doubled -= 2;
    } else {
        doubled += 1;
    }

    return SAMPLE_ADD(doubled, SAMPLE_SCALE);
}

int main(void)
{
    int input = 4;
    int values[3] = {1, 2, 3};
    int total = 0;

    for (int i = 0; i < 3; ++i) {
        total += values[i];
    }

    int result = adjust(SAMPLE_ADD(input, total));
    printf("%s result=%d\n", SAMPLE_LABEL, result);
    return result == 0;
}
