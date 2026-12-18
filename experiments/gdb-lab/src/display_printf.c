#include <stdio.h>

static int total;

static int accumulate(int value)
{
    int doubled = value * 2;

    total += doubled;
    return doubled;
}

static int record(int index)
{
    int saved = index + 5;

    total += saved;
    return saved;
}

int main(void)
{
    int counter;
    const char *name = "display-lab";
    double ratio = 1.5;

    setbuf(stdout, NULL);
    for (counter = 1; counter <= 3; ++counter) {
        int iteration = counter * 10;

        (void)accumulate(counter);
        printf("LOOP counter=%d iteration=%d total=%d\n",
               counter, iteration, total);
    }

    (void)record(counter);
    printf("DISPLAY_RESULT counter=%d total=%d name=%s ratio=%.2f\n",
           counter, total, name, ratio);
    return counter == 4 && total == 21 ? 0 : 1;
}
