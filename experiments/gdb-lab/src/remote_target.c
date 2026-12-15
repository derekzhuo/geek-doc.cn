static volatile unsigned long remote_answer;

__attribute__((noinline))
static void remote_loop(void)
{
    for (;;) {
        __asm__ volatile("wfi");
    }
}

void remote_main(void)
{
    remote_answer = 42;
    remote_loop();
}
