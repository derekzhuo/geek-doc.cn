int elf_sample_counter = 42;

int elf_sample_add(int a, int b)
{
    return a + b;
}

int main(int argc, char **argv)
{
    if (argc > 1 && argv[1][0] == 'c') {
        volatile int *p = (int *)0;
        return *p;
    }
    return elf_sample_add(elf_sample_counter, 1) - 43;
}
