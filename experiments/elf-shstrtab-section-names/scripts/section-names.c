int sample_value = 7;

int add_one(int x)
{
    return x + 1;
}

int main(void)
{
    return add_one(sample_value) == 8 ? 0 : 1;
}
