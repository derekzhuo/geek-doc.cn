extern int sample_counter;

int sample_add(int a, int b);

int main(void)
{
    int answer = sample_add(20, 22) + sample_counter;

    return answer == 49 ? 0 : 1;
}
