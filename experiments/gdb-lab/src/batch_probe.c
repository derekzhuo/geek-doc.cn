#define _POSIX_C_SOURCE 200809L

#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static unsigned int batch_marker = 0x5A18u;

static void batch_observe(int iteration)
{
    printf("OBSERVE_BODY iteration=%d marker=0x%x\n",
           iteration, batch_marker);
}

int main(int argc, char **argv)
{
    int iteration;

    setvbuf(stdout, NULL, _IONBF, 0);

    if (argc == 3 && strcmp(argv[1], "--exit-code") == 0) {
        int code = atoi(argv[2]);
        printf("CHILD_EXIT pid=%ld code=%d\n", (long)getpid(), code);
        return code;
    }

    if (argc == 3 && strcmp(argv[1], "--signal") == 0) {
        int sig;

        if (strcmp(argv[2], "ABRT") == 0) {
            sig = SIGABRT;
        } else if (strcmp(argv[2], "TERM") == 0) {
            sig = SIGTERM;
        } else {
            return 64;
        }

        printf("BEFORE_SIGNAL pid=%ld sig=%d\n", (long)getpid(), sig);
        signal(sig, SIG_DFL);
        raise(sig);
        return 65;
    }

    for (iteration = 1; iteration <= 3; ++iteration) {
        printf("BEFORE_OBSERVE iteration=%d\n", iteration);
        batch_observe(iteration);
        printf("AFTER_OBSERVE iteration=%d\n", iteration);
    }

    printf("PROGRAM_DONE iterations=3 marker=0x%x\n", batch_marker);
    return 0;
}
