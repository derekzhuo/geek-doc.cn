/* GDB-033 最小样本：catch fork / vfork / exec 与进程诞生现场。
 * 编译：gcc -g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer
 * 模式：
 *   fork    —— fork() 后父子各自打印 PID，父进程 waitpid；
 *   vfork   —— vfork() 后子进程立即 _exit，父进程 waitpid；
 *   exec    —— fork() 后子进程 execl("/bin/sh", ...) 执行 echo；
 *   quiet   —— 阴性对照：只做纯算术与 printf，不派生、不 exec。
 */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

static volatile unsigned long sink = 0;

static unsigned long spin_arith(unsigned long seed)
{
    unsigned long v = seed;
    for (int i = 0; i < 8; ++i) {
        v = v * 1103515245UL + 12345UL;
        sink = v;
    }
    return v;
}

int main(int argc, char **argv)
{
    const char *mode = (argc > 1) ? argv[1] : "fork";
    (void)spin_arith(5);

    if (strcmp(mode, "fork") == 0) {
        pid_t pid = fork();
        if (pid == 0) {
            printf("FORK_CHILD pid=%d ppid=%d\n", (int)getpid(), (int)getppid());
            fflush(stdout);
            _exit(0);
        }
        int status = 0;
        waitpid(pid, &status, 0);
        printf("FORK_PARENT pid=%d child=%d status=%d\n", (int)getpid(), (int)pid, status);
        return 0;
    }
    if (strcmp(mode, "vfork") == 0) {
        pid_t pid = vfork();
        if (pid == 0) {
            printf("VFORK_CHILD pid=%d ppid=%d\n", (int)getpid(), (int)getppid());
            fflush(stdout);
            _exit(0);
        }
        int status = 0;
        waitpid(pid, &status, 0);
        printf("VFORK_PARENT pid=%d child=%d status=%d\n", (int)getpid(), (int)pid, status);
        return 0;
    }
    if (strcmp(mode, "exec") == 0) {
        pid_t pid = fork();
        if (pid == 0) {
            printf("EXEC_BEFORE pid=%d\n", (int)getpid());
            fflush(stdout);
            execl("/bin/sh", "sh", "-c", "echo EXEC_CHILD_DONE", (char *)NULL);
            perror("execl");
            _exit(127);
        }
        int status = 0;
        waitpid(pid, &status, 0);
        printf("EXEC_PARENT pid=%d child=%d status=%d\n", (int)getpid(), (int)pid, status);
        return 0;
    }
    if (strcmp(mode, "quiet") == 0) {
        unsigned long v = spin_arith(9);
        printf("QUIET_PROBE v=%lu\n", v);
        return 0;
    }
    fprintf(stderr, "UNKNOWN_MODE %s\n", mode);
    return 2;
}
