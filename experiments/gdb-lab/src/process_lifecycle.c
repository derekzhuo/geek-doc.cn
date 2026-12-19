#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define TICK_COUNT 4

static volatile int lifecycle_stop_marker;

static void lifecycle_observe(int pid)
{
    lifecycle_stop_marker = pid;
}

static int write_pid_file(const char *path)
{
    FILE *file = fopen(path, "w");

    if (file == NULL) {
        perror("fopen pid file");
        return -1;
    }
    if (fprintf(file, "%d\n", (int)getpid()) < 0) {
        fclose(file);
        return -1;
    }
    if (fclose(file) != 0) {
        return -1;
    }
    return 0;
}

int main(int argc, char **argv)
{
    const char *pid_path = NULL;
    int pid = (int)getpid();

    setvbuf(stdout, NULL, _IONBF, 0);

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--pid-file") == 0 && i + 1 < argc) {
            pid_path = argv[++i];
        } else {
            fprintf(stderr, "usage: %s [--pid-file PATH]\n", argv[0]);
            return 64;
        }
    }

    if (pid_path != NULL && write_pid_file(pid_path) != 0) {
        return 65;
    }

    printf("LIFECYCLE_START pid=%d ppid=%d ticks=%d\n",
           pid, (int)getppid(), TICK_COUNT);
    lifecycle_observe(pid);
    printf("LIFECYCLE_OBSERVE pid=%d after-stop\n", pid);

    for (int i = 1; i <= TICK_COUNT; i++) {
        printf("LIFECYCLE_TICK pid=%d i=%d/%d\n", pid, i, TICK_COUNT);
        if (i < TICK_COUNT) {
            sleep(1);
        }
    }

    printf("LIFECYCLE_DONE pid=%d normal_return=0\n", pid);
    return 0;
}
