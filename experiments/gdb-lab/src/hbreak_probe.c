#define _GNU_SOURCE
#include <fcntl.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

/* 五个互不相同的叶子函数：用来占满 x86-64 的四个调试寄存器槽位。 */
__attribute__((noinline)) int slot_one(int x) { return x + 1; }
__attribute__((noinline)) int slot_two(int x) { return x + 2; }
__attribute__((noinline)) int slot_three(int x) { return x + 3; }
__attribute__((noinline)) int slot_four(int x) { return x + 4; }
__attribute__((noinline)) int slot_five(int x) { return x + 5; }

/* 单个函数对照：hbreak 与普通 break 的命中输出差在标题与断点类型列。 */
__attribute__((noinline)) int probe_single(int x) { return x * 3; }

/* x86-64 机器码：mov eax, 42 ; ret */
static const unsigned char ROCODE[] = {
    0xb8, 0x2a, 0x00, 0x00, 0x00,
    0xc3
};

static unsigned char *rocode_map(const char *path)
{
    int fd = open(path, O_CREAT | O_TRUNC | O_RDWR, 0644);
    if (fd < 0) {
        perror("open write");
        exit(2);
    }
    ssize_t n = write(fd, ROCODE, sizeof(ROCODE));
    if (n != (ssize_t)sizeof(ROCODE)) {
        perror("write");
        exit(2);
    }
    if (close(fd) != 0) {
        perror("close");
        exit(2);
    }

    fd = open(path, O_RDONLY);
    if (fd < 0) {
        perror("open read");
        exit(2);
    }
    void *p = mmap(NULL, 4096, PROT_READ | PROT_EXEC, MAP_SHARED, fd, 0);
    if (p == MAP_FAILED) {
        perror("mmap");
        exit(2);
    }
    if (close(fd) != 0) {
        perror("close");
        exit(2);
    }
    return (unsigned char *)p;
}

static void run_slots(void)
{
    int total = 0;
    total += slot_one(1);
    total += slot_two(1);
    total += slot_three(1);
    total += slot_four(1);
    total += slot_five(1);
    printf("SLOTS_TOTAL=%d\n", total);
}

static void run_rocode(const char *path)
{
    unsigned char *code = rocode_map(path);
    printf("ROCODE_ADDR=%p LEN=%zu\n", (void *)code, sizeof(ROCODE));
    fflush(stdout);
    int (*code_fn)(void) = (int (*)(void))(void *)code;
    int result = code_fn();
    printf("ROCODE_RET=%d\n", result);
    fflush(stdout);
    if (munmap(code, 4096) != 0) {
        perror("munmap");
        exit(2);
    }
}

int main(int argc, char **argv)
{
    const char *mode = argc > 1 ? argv[1] : "single";
    if (strcmp(mode, "single") == 0) {
        int r = probe_single(7);
        printf("PROBE_SINGLE=%d\n", r);
    } else if (strcmp(mode, "slots") == 0) {
        run_slots();
    } else if (strcmp(mode, "rocode") == 0) {
        run_rocode(argc > 2 ? argv[2] : "build/hbreak-probe/rocode.bin");
    } else {
        fprintf(stderr, "unknown mode %s\n", mode);
        return 2;
    }
    return 0;
}
