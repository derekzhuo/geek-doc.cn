#define _GNU_SOURCE
#include <fcntl.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

/* 软件断点会改写这里的第一条指令：noinline 保证独立入口。 */
__attribute__((noinline)) int probe_single(int x) { return x * 3; }

/* 供 GDB 从被调试进程内部读取一个字节，验证 0xCC 是否真的在地址空间里。 */
__attribute__((noinline)) unsigned char peek_byte(unsigned long addr)
{
    return *(volatile unsigned char *)addr;
}

/* x86-64 机器码：mov eax, 42 ; ret */
static const unsigned char ROCODE[] = {
    0xb8, 0x2a, 0x00, 0x00, 0x00,
    0xc3
};

/* 一条裸 int3（0xCC）紧接 mov eax, 42; ret：用来看命中瞬间的 RIP 落在哪一字节。 */
static const unsigned char TRAPCODE[] = {
    0xcc, 0xb8, 0x2a, 0x00, 0x00, 0x00, 0xc3
};

static void write_rocode_file(const char *path)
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
}

static unsigned char *map_shared_ro(const char *path)
{
    write_rocode_file(path);
    int fd = open(path, O_RDONLY);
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

static unsigned char *map_private_file_ro(const char *path)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        perror("open read");
        exit(2);
    }
    void *p = mmap(NULL, 4096, PROT_READ | PROT_EXEC, MAP_PRIVATE, fd, 0);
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

static unsigned char *map_anon_rx(void)
{
    void *p = mmap(NULL, 4096, PROT_READ | PROT_WRITE,
                   MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED) {
        perror("mmap");
        exit(2);
    }
    memcpy(p, ROCODE, sizeof(ROCODE));
    if (mprotect(p, 4096, PROT_READ | PROT_EXEC) != 0) {
        perror("mprotect");
        exit(2);
    }
    return (unsigned char *)p;
}

static unsigned char *map_trapcode_rx(void)
{
    void *p = mmap(NULL, 4096, PROT_READ | PROT_WRITE,
                   MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED) {
        perror("mmap");
        exit(2);
    }
    memcpy(p, TRAPCODE, sizeof(TRAPCODE));
    if (mprotect(p, 4096, PROT_READ | PROT_EXEC) != 0) {
        perror("mprotect");
        exit(2);
    }
    return (unsigned char *)p;
}

static void run_code(const char *label, unsigned char *code)
{
    printf("%s_ADDR=%p LEN=%zu\n", label, (void *)code, sizeof(ROCODE));
    fflush(stdout);
    int (*code_fn)(void) = (int (*)(void))(void *)code;
    int result = code_fn();
    printf("%s_RET=%d\n", label, result);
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
    } else if (strcmp(mode, "twice") == 0) {
        int total = probe_single(1);
        total += probe_single(2);
        printf("TWICE_TOTAL=%d\n", total);
    } else if (strcmp(mode, "shared") == 0) {
        run_code("SHARED", map_shared_ro(argc > 2 ? argv[2] : "build/software-int3/rocode.bin"));
    } else if (strcmp(mode, "anonrx") == 0) {
        run_code("ANONRX", map_anon_rx());
    } else if (strcmp(mode, "trapcode") == 0) {
        unsigned char *trap = map_trapcode_rx();
        printf("TRAP_ADDR=%p LEN=%zu\n", (void *)trap, sizeof(TRAPCODE));
        fflush(stdout);
        int (*trap_fn)(void) = (int (*)(void))(void *)trap;
        int result = trap_fn();
        printf("TRAP_RET=%d\n", result);
        fflush(stdout);
        if (munmap(trap, 4096) != 0) {
            perror("munmap");
            exit(2);
        }
    } else if (strcmp(mode, "privfile") == 0) {
        const char *path = argc > 2 ? argv[2] : "build/software-int3/rocode.bin";
        write_rocode_file(path);
        run_code("PRIVFILE", map_private_file_ro(path));
    } else {
        fprintf(stderr, "unknown mode %s\n", mode);
        return 2;
    }
    return 0;
}
