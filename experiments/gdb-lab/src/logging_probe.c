#define _POSIX_C_SOURCE 200809L

#include <stdio.h>
#include <unistd.h>

static unsigned long logging_marker = 0x474442303139UL;
static unsigned long page_data[32];

static void logging_observe(int iteration)
{
    printf("OBSERVE iteration=%d marker=0x%lx\n",
           iteration, logging_marker);
}

int main(void)
{
    int i;

    setvbuf(stdout, NULL, _IONBF, 0);
    for (i = 0; i < 32; ++i) {
        page_data[i] = 0x1900UL + (unsigned long)i;
    }

    printf("INFERIOR_BEGIN pid=%ld\n", (long)getpid());
    logging_observe(1);
    printf("INFERIOR_END\n");
    return 0;
}
