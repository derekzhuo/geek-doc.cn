#define _POSIX_C_SOURCE 200809L

#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static volatile long invocation_marker = 0x2468;

static void print_arguments(int argc, char **argv)
{
    int i;

    printf("ARGC=%d\n", argc);
    for (i = 0; i < argc; ++i) {
        printf("ARG[%d]=<%s>\n", i, argv[i]);
    }
}

static int idle_with_heartbeat(int seconds)
{
    struct timespec interval = {0, 200000000L};
    int ticks = seconds * 5;
    int i;

    printf("READY pid=%ld marker=0x%lx\n",
           (long)getpid(), invocation_marker);
    for (i = 1; i <= ticks; ++i) {
        nanosleep(&interval, NULL);
        printf("TICK=%02d pid=%ld marker=0x%lx\n",
               i, (long)getpid(), invocation_marker);
    }
    printf("IDLE_DONE pid=%ld\n", (long)getpid());
    return 0;
}

int main(int argc, char **argv)
{
    setvbuf(stdout, NULL, _IONBF, 0);

    if (argc == 3 && strcmp(argv[1], "--idle") == 0) {
        return idle_with_heartbeat(atoi(argv[2]));
    }

    print_arguments(argc, argv);

    if (argc == 3 && strcmp(argv[1], "--exit-code") == 0) {
        return atoi(argv[2]);
    }

    if (argc == 2 && strcmp(argv[1], "--abort") == 0) {
        raise(SIGABRT);
    }

    printf("INVOCATION_NORMAL pid=%ld\n", (long)getpid());
    return 0;
}
