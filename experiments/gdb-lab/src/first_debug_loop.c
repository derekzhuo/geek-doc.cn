#include <stdio.h>

static int calculate_result(int left, int right)
{
    const int bias = 7;
    int sum = left + right + bias;

    printf("CALC_OBSERVE left=%d right=%d bias=%d sum=%d\n",
           left, right, bias, sum);
    return sum;
}

static int run_case(int input)
{
    int caller_token = 41;
    int subtotal = calculate_result(input, 3);
    int total = subtotal + caller_token;

    printf("CASE_DONE input=%d subtotal=%d total=%d caller_token=%d\n",
           input, subtotal, total, caller_token);
    return total;
}

int main(void)
{
    int input = 11;
    int final_result = run_case(input);

    printf("FIRST_LOOP_DONE input=%d result=%d\n", input, final_result);
    return final_result == 62 ? 0 : 1;
}
