#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/utsname.h>
#include <unistd.h>

static char dev_path[512];

static int read_text(const char *path, char *buf, size_t size) {
    int fd = open(path, O_RDONLY);
    ssize_t n;
    if (fd < 0) return -1;
    n = read(fd, buf, size - 1);
    close(fd);
    if (n < 0) return -1;
    while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == '\0')) --n;
    buf[n] = '\0';
    return 0;
}

static int find_edu(char *bdf, size_t bdf_size) {
    DIR *dir = opendir("/sys/bus/pci/devices");
    struct dirent *entry;
    if (!dir) return -1;

    while ((entry = readdir(dir)) != NULL) {
        char path[640];
        char vendor[32] = {0};
        char device[32] = {0};
        snprintf(path, sizeof(path), "/sys/bus/pci/devices/%s/vendor", entry->d_name);
        if (read_text(path, vendor, sizeof(vendor)) != 0) continue;
        snprintf(path, sizeof(path), "/sys/bus/pci/devices/%s/device", entry->d_name);
        if (read_text(path, device, sizeof(device)) != 0) continue;
        if (strcmp(vendor, "0x1234") == 0 && strcmp(device, "0x11e8") == 0) {
            snprintf(bdf, bdf_size, "%s", entry->d_name);
            snprintf(dev_path, sizeof(dev_path), "/sys/bus/pci/devices/%s", entry->d_name);
            closedir(dir);
            return 0;
        }
    }
    closedir(dir);
    return -1;
}

static void print_config(const char *bdf) {
    char path[640];
    unsigned char config[64];
    int fd;
    ssize_t n;
    int i;

    snprintf(path, sizeof(path), "%s/config", dev_path);
    fd = open(path, O_RDWR);
    if (fd < 0) {
        printf("config_open_error=%s\n", strerror(errno));
        return;
    }
    n = pread(fd, config, sizeof(config), 0);
    if (n < 0) {
        printf("config_read_error=%s\n", strerror(errno));
        close(fd);
        return;
    }
    printf("config_bytes=%zd\n", n);
    for (i = 0; i < n; i += 16) {
        int j;
        printf("cfg %02x:", i);
        for (j = i; j < n && j < i + 16; ++j) printf(" %02x", config[j]);
        printf("\n");
    }

    if (n >= 6) {
        uint16_t command = (uint16_t)config[4] | ((uint16_t)config[5] << 8);
        uint16_t updated = command | 0x2;
        printf("pci_command_before=0x%04x\n", command);
        if (!(command & 0x2)) {
            if (pwrite(fd, &updated, sizeof(updated), 4) == sizeof(updated)) {
                printf("pci_command_after=0x%04x\n", updated);
            } else {
                printf("pci_command_write_error=%s\n", strerror(errno));
            }
        }
    }
    close(fd);

    snprintf(path, sizeof(path), "%s/resource", dev_path);
    fd = open(path, O_RDONLY);
    if (fd >= 0) {
        char resources[4096];
        n = read(fd, resources, sizeof(resources) - 1);
        close(fd);
        if (n > 0) {
            resources[n] = '\0';
            printf("$ cat /sys/bus/pci/devices/%s/resource\n%s", bdf, resources);
        }
    }
}

static volatile uint32_t *bar;

static void read32(unsigned offset) {
    uint32_t value;
    printf("READ_BEGIN offset=0x%02x width=4\n", offset);
    value = bar[offset / 4];
    __sync_synchronize();
    printf("READ_RESULT offset=0x%02x value=0x%08x\n", offset, value);
}

static void write32(unsigned offset, uint32_t value) {
    printf("WRITE_BEGIN offset=0x%02x width=4 value=0x%08x\n", offset, value);
    bar[offset / 4] = value;
    __sync_synchronize();
    printf("WRITE_SUBMITTED offset=0x%02x value=0x%08x\n", offset, value);
}

int main(void) {
    int console;
    int fd;
    void *mapping;
    char bdf[256] = {0};
    struct utsname uts;

    mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
    console = open("/dev/ttyS1", O_RDWR);
    if (console < 0) {
        mknod("/dev/ttyS1", S_IFCHR | 0600, makedev(4, 65));
        console = open("/dev/ttyS1", O_RDWR);
    }
    if (console >= 0) {
        dup2(console, STDIN_FILENO);
        dup2(console, STDOUT_FILENO);
        dup2(console, STDERR_FILENO);
        if (console > STDERR_FILENO) close(console);
    }
    setvbuf(stdout, NULL, _IONBF, 0);
    mount("sysfs", "/sys", "sysfs", 0, NULL);

    printf("PB018_GUEST_COLLECTION_BEGIN\n");
    if (uname(&uts) == 0) printf("guest_kernel=%s %s %s\n", uts.sysname, uts.release, uts.machine);

    if (find_edu(bdf, sizeof(bdf)) != 0) {
        printf("EDU_DEVICE_NOT_FOUND\n");
        goto out;
    }
    printf("edu_bdf=%s\n", bdf);
    print_config(bdf);

    char resource_path[640];
    snprintf(resource_path, sizeof(resource_path), "%s/resource0", dev_path);
    fd = open(resource_path, O_RDWR | O_SYNC);
    if (fd < 0) {
        printf("resource0_open_error=%s\n", strerror(errno));
        goto out;
    }
    mapping = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (mapping == MAP_FAILED) {
        printf("resource0_mmap_error=%s\n", strerror(errno));
        close(fd);
        goto out;
    }
    bar = (volatile uint32_t *)mapping;

    printf("$ /init: MMIO probe on %s/resource0\n", dev_path);
    printf("PB018_TRACE_READY\n");
    sleep(5);

    read32(0x00);
    read32(0x04);
    write32(0x04, 0x12345678u);
    read32(0x04);
    write32(0x04, 0xa5a55a5au);
    read32(0x04);
    write32(0x04, 0x00000000u);
    read32(0x04);
    printf("mmio_probe_rc=0\n");
    printf("PB018_PROBE_DONE\n");
    sleep(2);

    munmap(mapping, 4096);
    close(fd);

out:
    printf("PB018_GUEST_COLLECTION_END\n");
    sync();
    fd = open("/dev/ttyS0", O_WRONLY);
    if (fd >= 0) {
        ssize_t written = write(fd, "PB018_COLLECTION_DONE\n", 22);
        (void)written;
        close(fd);
    }
    reboot(RB_POWER_OFF);
    sleep(5);
    return 1;
}
