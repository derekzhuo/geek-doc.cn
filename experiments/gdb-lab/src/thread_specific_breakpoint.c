#define _POSIX_C_SOURCE 200809L

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

#define WORKERS 3
#define ROUNDS 2

static pthread_barrier_t start_barrier;
static pthread_barrier_t ready_barrier;
static pthread_mutex_t turn_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t turn_cond = PTHREAD_COND_INITIALIZER;
static int turn = 0;
static int total = 0;

/* 让三个工作线程按 0 -> 1 -> 2 的固定顺序进入观察点，
   这样 GDB 的停止线程号和停止次序可以稳定复现。 */
static int wait_turn(int idx)
{
    pthread_mutex_lock(&turn_mutex);
    while (turn % WORKERS != idx) {
        pthread_cond_wait(&turn_cond, &turn_mutex);
    }
    int seq = turn / WORKERS;
    turn += 1;
    pthread_cond_broadcast(&turn_cond);
    pthread_mutex_unlock(&turn_mutex);
    return seq;
}

__attribute__((noinline)) static int observe(int seq, int idx, int round)
{
    int value = seq * 10 + idx;
    printf("OBSERVE seq=%d idx=%d round=%d value=%d\n", seq, idx, round, value);
    return value;
}

static void *worker(void *arg)
{
    int idx = *(int *)arg;

    pthread_barrier_wait(&start_barrier);
    pthread_barrier_wait(&ready_barrier);
    for (int round = 0; round < ROUNDS; ++round) {
        int seq = wait_turn(idx);
        observe(seq, idx, round);
    }
    return NULL;
}

int main(void)
{
    pthread_t threads[WORKERS];
    int indexes[WORKERS] = {0, 1, 2};

    setbuf(stdout, NULL);
    pthread_barrier_init(&start_barrier, NULL, WORKERS + 1);
    pthread_barrier_init(&ready_barrier, NULL, WORKERS + 1);
    for (int i = 0; i < WORKERS; ++i) {
        if (pthread_create(&threads[i], NULL, worker, &indexes[i]) != 0) {
            fprintf(stderr, "pthread_create failed\n");
            return 2;
        }
    }
    pthread_barrier_wait(&start_barrier);
    int attached = 1;
    printf("ALL_THREADS_READY attached=%d\n", attached);
    pthread_barrier_wait(&ready_barrier);
    for (int i = 0; i < WORKERS; ++i) {
        pthread_join(threads[i], NULL);
    }
    total = turn;
    printf("TSB_DONE workers=%d rounds=%d total=%d\n", WORKERS, ROUNDS, total);
    pthread_barrier_destroy(&start_barrier);
    pthread_barrier_destroy(&ready_barrier);
    return total == WORKERS * ROUNDS ? 0 : 1;
}
