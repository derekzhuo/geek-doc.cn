#define _POSIX_C_SOURCE 200809L

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static volatile long session_marker = 0x51A7;

__attribute__((noinline))
static int examine_value(int input)
{
    volatile int derived = input + 5;

    session_marker = (long)derived;
    printf("examine_value input=%d derived=%d marker=0x%lx\n",
           input, derived, session_marker);
    return derived;
}

__attribute__((noinline))
static void crash_at_null(void)
{
    volatile long crash_local = 0xC0FFEE;
    volatile int *null_pointer = NULL;

    (void)crash_local;
    *null_pointer = 42;
}

static void idle_loop(int seconds)
{
    struct timespec remaining = { seconds, 0 };

    while (nanosleep(&remaining, &remaining) != 0) {
    }
}

int main(int argc, char **argv)
{
    setvbuf(stdout, NULL, _IONBF, 0);

    if (argc == 3 && strcmp(argv[1], "--demo") == 0) {
        int input = atoi(argv[2]);
        int result = examine_value(input);
        return result == input + 5 ? 0 : 1;
    }

    if (argc == 3 && strcmp(argv[1], "--idle") == 0) {
        int seconds = atoi(argv[2]);
        printf("READY pid=%ld marker=0x%lx\n",
               (long)getpid(), session_marker);
        idle_loop(seconds);
        printf("IDLE_DONE pid=%ld\n", (long)getpid());
        return 0;
    }

    if (argc == 2 && strcmp(argv[1], "--crash") == 0) {
        session_marker = 0xC0DE;
        crash_at_null();
        return 0;
    }

    fprintf(stderr,
            "usage: %s --demo N | --idle SECONDS | --crash\n",
            argv[0]);
    return 2;
}
