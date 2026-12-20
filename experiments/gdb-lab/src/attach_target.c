#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static volatile long attach_marker = 0x5A16;
static volatile int attach_tick_seen = 0;
static volatile sig_atomic_t attach_signal_count = 0;

static long elapsed_ms(const struct timespec *start, const struct timespec *now)
{
    long seconds = (long)(now->tv_sec - start->tv_sec);
    long nanoseconds = (long)(now->tv_nsec - start->tv_nsec);

    return seconds * 1000L + nanoseconds / 1000000L;
}

static void on_sigusr1(int signo)
{
    (void)signo;
    attach_signal_count++;
}

__attribute__((noinline))
static int heartbeat_step(int index, long interval_ms,
                          const struct timespec *start)
{
    struct timespec interval;
    struct timespec now;
    int interrupted = 0;

    interval.tv_sec = interval_ms / 1000L;
    interval.tv_nsec = (interval_ms % 1000L) * 1000000L;

    while (nanosleep(&interval, &interval) != 0) {
        if (errno != EINTR) {
            perror("nanosleep");
            break;
        }
        interrupted = 1;
        clock_gettime(CLOCK_MONOTONIC, &now);
        printf("SIGNAL=SIGUSR1 count=%d t_ms=%ld pid=%ld\n",
               (int)attach_signal_count, elapsed_ms(start, &now),
               (long)getpid());
    }

    clock_gettime(CLOCK_MONOTONIC, &now);
    attach_tick_seen = index;
    printf("TICK=%02d t_ms=%ld pid=%ld marker=0x%lx\n",
           index, elapsed_ms(start, &now), (long)getpid(), attach_marker);
    return interrupted;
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
    int ticks = 30;
    long interval_ms = 100;
    struct sigaction action;
    struct timespec start;
    int i;

    for (i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--pid-file") == 0 && i + 1 < argc) {
            pid_path = argv[++i];
        } else if (strcmp(argv[i], "--ticks") == 0 && i + 1 < argc) {
            ticks = atoi(argv[++i]);
        } else if (strcmp(argv[i], "--interval-ms") == 0 && i + 1 < argc) {
            interval_ms = atol(argv[++i]);
        } else {
            fprintf(stderr,
                    "usage: %s [--pid-file PATH] [--ticks N] [--interval-ms MS]\n",
                    argv[0]);
            return 64;
        }
    }

    if (ticks <= 0 || interval_ms <= 0) {
        fprintf(stderr, "ticks and interval-ms must be positive\n");
        return 64;
    }

    setvbuf(stdout, NULL, _IONBF, 0);
    memset(&action, 0, sizeof(action));
    action.sa_handler = on_sigusr1;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGUSR1, &action, NULL) != 0) {
        perror("sigaction");
        return 1;
    }

    if (pid_path != NULL && write_pid_file(pid_path) != 0) {
        return 1;
    }

    clock_gettime(CLOCK_MONOTONIC, &start);
    printf("START pid=%ld marker=0x%lx ticks=%d interval_ms=%ld\n",
           (long)getpid(), attach_marker, ticks, interval_ms);
    printf("READY pid=%ld marker=0x%lx\n", (long)getpid(), attach_marker);

    for (i = 1; i <= ticks; i++) {
        heartbeat_step(i, interval_ms, &start);
    }

    printf("DONE pid=%ld ticks=%d signals=%d\n",
           (long)getpid(), ticks, (int)attach_signal_count);
    return 0;
}
