#define _FILE_OFFSET_BITS 64
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

/*
 * Sustained read pressure helper. Each pass advises the kernel to drop the
 * file's page cache, then re-reads the whole file so the pressure comes from
 * real block reads instead of warm cache hits. Loops until killed.
 */
int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: %s <file>\n", argv[0]);
        return 2;
    }
    char *buf = malloc(1024 * 1024);
    if (!buf) {
        perror("malloc");
        return 2;
    }
    for (;;) {
        int fd = open(argv[1], O_RDONLY);
        if (fd < 0) {
            perror("open");
            return 2;
        }
        posix_fadvise(fd, 0, 0, POSIX_FADV_DONTNEED);
        ssize_t n;
        volatile unsigned long sink = 0;
        while ((n = read(fd, buf, 1024 * 1024)) > 0) {
            sink += (unsigned char)buf[n - 1];
        }
        if (n < 0) {
            perror("read");
            return 2;
        }
        close(fd);
        (void)sink;
    }
}
