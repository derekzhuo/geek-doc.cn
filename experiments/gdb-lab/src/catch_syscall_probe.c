/* GDB-032 最小样本：catch syscall 跟踪系统调用入口和返回。
 * 编译：gcc -g -O0 -std=c11 -Wall -Wextra -fno-omit-frame-pointer
 * 模式：
 *   write     —— 调用一次 libc write(1, ...)，并在其前后各做一段纯算术；
 *   two       —— 连续两次 write(1, ...)，用于核对命中计数与入口/返回配对；
 *   quiet     —— 阴性对照：除运行库启动/退出外不主动发起任何系统调用。
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static volatile unsigned long sink = 0;

static unsigned long spin_arith(unsigned long seed)
{
    unsigned long v = seed;
    for (int i = 0; i < 16; ++i) {
        v = v * 1103515245UL + 12345UL;
        sink = v;
    }
    return v;
}

int main(int argc, char **argv)
{
    const char *mode = (argc > 1) ? argv[1] : "write";
    const char msg[] = "SYSCALL_PROBE_WRITE\n";
    const char msg2[] = "SYSCALL_PROBE_SECOND\n";

    if (strcmp(mode, "write") == 0) {
        unsigned long before = spin_arith(7);
        ssize_t n = write(STDOUT_FILENO, msg, sizeof(msg) - 1);
        unsigned long after = spin_arith(11);
        printf("WRITE_DONE n=%zd before=%lu after=%lu\n", n, before, after);
        return 0;
    }
    if (strcmp(mode, "two") == 0) {
        ssize_t n1 = write(STDOUT_FILENO, msg, sizeof(msg) - 1);
        ssize_t n2 = write(STDOUT_FILENO, msg2, sizeof(msg2) - 1);
        printf("TWO_DONE n1=%zd n2=%zd\n", n1, n2);
        return 0;
    }
    if (strcmp(mode, "quiet") == 0) {
        /* 阴性对照：不调用 printf，避免 stdio 缓冲刷新触发 write(2) */
        (void)spin_arith(3);
        return 0;
    }
    fprintf(stderr, "UNKNOWN_MODE %s\n", mode);
    return 2;
}
