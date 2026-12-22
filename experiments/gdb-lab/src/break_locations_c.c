#include <stdio.h>

static int c_function(int value)
{
    int doubled = value * 2;

    printf("C_FUNCTION value=%d doubled=%d\n", value, doubled);
    return doubled;
}

static int line_target(int value)
{
    int adjusted = value + 10;
    int multiplied = adjusted * 3;

    printf("LINE_TARGET adjusted=%d multiplied=%d\n", adjusted, multiplied);
    return multiplied;
}

static int address_target(int value)
{
    int offset = value + 1;

    printf("ADDRESS_TARGET offset=%d\n", offset);
    return offset;
}

static int label_target(int value)
{
    int result = value + 5;

    goto observe_label;

observe_label:
    printf("LABEL_TARGET result=%d\n", result);
    return result;
}

int main(void)
{
    setbuf(stdout, NULL);

    int first = c_function(7);
    int second = line_target(4);
    int third = address_target(9);
    int fourth = label_target(6);
    int total = first + second + third + fourth;

    printf("C_LOCATIONS_DONE total=%d\n", total);
    return total == 77 ? 0 : 1;
}
