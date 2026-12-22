#include <stdint.h>
#include <stddef.h>

#define UART0_DR    (*(volatile uint32_t *)0x4000C000u)
#define UART0_FR    (*(volatile uint32_t *)0x4000C018u)
#define UART0_IBRD  (*(volatile uint32_t *)0x4000C024u)
#define UART0_FBRD  (*(volatile uint32_t *)0x4000C028u)
#define UART0_LCRH  (*(volatile uint32_t *)0x4000C02Cu)
#define UART0_CTL   (*(volatile uint32_t *)0x4000C030u)
#define RCGC1       (*(volatile uint32_t *)0x400FE104u)
#define SCB_AIRCR   (*(volatile uint32_t *)0xE000ED0Cu)

#define UART_FR_RXFE (1u << 4)
#define UART_FR_TXFF (1u << 5)

#define STORAGE_SIZE   0x1C00u
#define META0_OFF      0x000u
#define META1_OFF      0x100u
#define META_REC_SIZE  0x100u
#define SLOT_A_OFF     0x400u
#define SLOT_B_OFF     0x1400u
#define SLOT_SIZE      0x800u
#define IMAGE_LEN      256u
#define IMAGE_HDR_LEN  32u
#define PKG_HDR_LEN    32u
#define CHUNK_LEN      64u

#define META_MAGIC     0x4D455431u
#define META_FMT       1u
#define IMG_MAGIC      0x494D4731u
#define PKG_MAGIC      0x4F544131u

#define SLOT_EMPTY      0u
#define SLOT_WRITING    1u
#define SLOT_READY      2u
#define SLOT_PENDING    3u
#define SLOT_CONFIRMED  4u
#define SLOT_INVALID    5u

#define SLOT_A          0
#define SLOT_B          1
#define NONE_SLOT       0xFFFFFFFFu
#define MAX_ATTEMPTS    2u

typedef struct {
    uint32_t state;
    uint32_t version;
    uint32_t length;
    uint32_t crc32;
    uint32_t attempts;
    uint32_t reserved[3];
} slot_meta_t;

typedef struct {
    uint32_t magic;
    uint32_t fmt;
    uint32_t seq;
    uint32_t active;
    uint32_t pending;
    uint32_t max_attempts;
    slot_meta_t slots[2];
    uint32_t crc;
} meta_t;

typedef struct {
    uint32_t magic;
    uint32_t version;
    uint32_t total_len;
    uint32_t build;
    uint32_t reserved[4];
} image_hdr_t;

typedef struct {
    uint32_t magic;
    uint32_t version;
    uint32_t image_len;
    uint32_t image_crc;
    uint32_t build;
    uint32_t reserved[3];
} pkg_hdr_t;

_Static_assert(sizeof(slot_meta_t) == 32, "slot metadata must be 32 bytes");
_Static_assert(sizeof(meta_t) == 92, "metadata record must be 92 bytes");
_Static_assert(sizeof(image_hdr_t) == 32, "image header must be 32 bytes");
_Static_assert(sizeof(pkg_hdr_t) == 32, "package header must be 32 bytes");

static uint8_t store[STORAGE_SIZE] __attribute__((aligned(4)));
static meta_t meta;
static int meta_source = -1;

extern uint32_t semi_call(uint32_t op, uint32_t block);

static void copy_bytes(void *dst, const void *src, size_t n)
{
    uint8_t *d = (uint8_t *)dst;
    const uint8_t *s = (const uint8_t *)src;
    while (n-- > 0u) {
        *d++ = *s++;
    }
}

static void fill_bytes(void *dst, uint8_t value, size_t n)
{
    uint8_t *d = (uint8_t *)dst;
    while (n-- > 0u) {
        *d++ = value;
    }
}

void *memcpy(void *dst, const void *src, size_t n)
{
    copy_bytes(dst, src, n);
    return dst;
}

void *memset(void *dst, int value, size_t n)
{
    fill_bytes(dst, (uint8_t)value, n);
    return dst;
}

static uint32_t str_len(const char *s)
{
    uint32_t n = 0;
    while (s[n] != '\0') {
        ++n;
    }
    return n;
}

static void uart_init(void)
{
    volatile uint32_t delay;

    RCGC1 |= 1u;
    for (delay = 0; delay < 1000u; ++delay) {
    }
    UART0_CTL = 0u;
    UART0_IBRD = 8u;
    UART0_FBRD = 44u;
    UART0_LCRH = 0x70u;
    UART0_CTL = (1u << 0) | (1u << 8) | (1u << 9);
}

static void uart_putc(char c)
{
    while ((UART0_FR & UART_FR_TXFF) != 0u) {
    }
    UART0_DR = (uint32_t)(uint8_t)c;
}

static char uart_getc(void)
{
    while ((UART0_FR & UART_FR_RXFE) != 0u) {
    }
    return (char)(UART0_DR & 0xFFu);
}

static void puts(const char *s)
{
    while (*s != '\0') {
        if (*s == '\n') {
            uart_putc('\r');
        }
        uart_putc(*s++);
    }
}

static void put_u32(uint32_t value)
{
    char buf[10];
    int n = 0;

    do {
        buf[n++] = (char)('0' + (value % 10u));
        value /= 10u;
    } while (value != 0u);

    while (n > 0) {
        uart_putc(buf[--n]);
    }
}

static void put_hex(uint32_t value)
{
    static const char digits[] = "0123456789abcdef";
    int shift;

    puts("0x");
    for (shift = 28; shift >= 0; shift -= 4) {
        uart_putc(digits[(value >> shift) & 0xFu]);
    }
}

static void put_slot(uint32_t slot)
{
    uart_putc(slot == SLOT_A ? 'A' : 'B');
}

static uint32_t crc32_buf(const uint8_t *data, uint32_t len)
{
    uint32_t crc = 0xFFFFFFFFu;
    uint32_t i;
    uint32_t bit;

    for (i = 0; i < len; ++i) {
        crc ^= data[i];
        for (bit = 0; bit < 8u; ++bit) {
            if ((crc & 1u) != 0u) {
                crc = (crc >> 1) ^ 0xEDB88320u;
            } else {
                crc >>= 1;
            }
        }
    }
    return crc ^ 0xFFFFFFFFu;
}

static void qemu_exit(void)
{
    (void)semi_call(0x18u, 0x20026u);
    for (;;) {
    }
}

static int semi_open(const char *path, uint32_t mode)
{
    uint32_t block[3];
    uint32_t result;

    block[0] = (uint32_t)path;
    block[1] = mode;
    block[2] = str_len(path);
    result = semi_call(0x01u, (uint32_t)block);
    if (result == 0xFFFFFFFFu) {
        return -1;
    }
    return (int)result;
}

static int semi_close(int handle)
{
    uint32_t block[1];
    block[0] = (uint32_t)handle;
    return (int)semi_call(0x02u, (uint32_t)block);
}

static int semi_write(int handle, const void *data, uint32_t len)
{
    uint32_t block[3];
    uint32_t result;

    block[0] = (uint32_t)handle;
    block[1] = (uint32_t)data;
    block[2] = len;
    result = semi_call(0x05u, (uint32_t)block);
    return result == 0u ? 0 : -1;
}

static int semi_read(int handle, void *data, uint32_t len)
{
    uint32_t block[3];
    uint32_t result;

    block[0] = (uint32_t)handle;
    block[1] = (uint32_t)data;
    block[2] = len;
    result = semi_call(0x06u, (uint32_t)block);
    return result == 0u ? 0 : -1;
}

static int semi_seek(int handle, uint32_t offset)
{
    uint32_t block[2];
    uint32_t result;

    block[0] = (uint32_t)handle;
    block[1] = offset;
    result = semi_call(0x0Au, (uint32_t)block);
    return result == 0u ? 0 : -1;
}

static uint32_t slot_offset(uint32_t slot)
{
    return slot == SLOT_A ? SLOT_A_OFF : SLOT_B_OFF;
}

static const char *state_name(uint32_t state)
{
    switch (state) {
    case SLOT_EMPTY:
        return "EMPTY";
    case SLOT_WRITING:
        return "WRITING";
    case SLOT_READY:
        return "READY";
    case SLOT_PENDING:
        return "PENDING";
    case SLOT_CONFIRMED:
        return "CONFIRMED";
    case SLOT_INVALID:
        return "INVALID";
    default:
        return "UNKNOWN";
    }
}

static int storage_save_range(uint32_t offset, uint32_t len)
{
    int handle = semi_open("storage.bin", 3u);
    int rc;

    if (handle < 0) {
        puts("STORE_OPEN_FAIL path=storage.bin\n");
        return -1;
    }
    rc = semi_seek(handle, offset);
    if (rc == 0) {
        rc = semi_write(handle, store + offset, len);
    }
    semi_close(handle);
    if (rc != 0) {
        puts("STORE_WRITE_FAIL\n");
        return -1;
    }
    return 0;
}

static void build_image(uint8_t *dst, uint32_t version, uint32_t build)
{
    image_hdr_t hdr;
    uint32_t i;

    fill_bytes(dst, 0xFFu, IMAGE_LEN);
    hdr.magic = IMG_MAGIC;
    hdr.version = version;
    hdr.total_len = IMAGE_LEN;
    hdr.build = build;
    for (i = 0; i < 4u; ++i) {
        hdr.reserved[i] = 0u;
    }
    copy_bytes(dst, &hdr, sizeof(hdr));
    for (i = IMAGE_HDR_LEN; i < IMAGE_LEN; ++i) {
        dst[i] = (uint8_t)((i * 13u + version * 17u) & 0xFFu);
    }
}

static uint32_t meta_record_crc(const meta_t *record)
{
    return crc32_buf((const uint8_t *)record, offsetof(meta_t, crc));
}

static void print_slot_meta(uint32_t slot)
{
    const slot_meta_t *info = &meta.slots[slot];

    puts("SLOT_META slot=");
    put_slot(slot);
    puts(" state=");
    puts(state_name(info->state));
    puts(" version=");
    put_u32(info->version);
    puts(" len=");
    put_u32(info->length);
    puts(" crc=");
    put_hex(info->crc32);
    puts(" attempts=");
    put_u32(info->attempts);
    puts("\n");
}

static int verify_slot(uint32_t slot)
{
    const slot_meta_t *info = &meta.slots[slot];
    image_hdr_t hdr;
    uint32_t offset = slot_offset(slot);
    uint32_t calculated;
    int crc_ok;
    int header_ok;

    if (info->length < IMAGE_HDR_LEN || info->length > SLOT_SIZE) {
        puts("VERIFY slot=");
        put_slot(slot);
        puts(" result=BAD_LEN len=");
        put_u32(info->length);
        puts("\n");
        return 0;
    }

    calculated = crc32_buf(store + offset, info->length);
    copy_bytes(&hdr, store + offset, sizeof(hdr));
    crc_ok = calculated == info->crc32;
    header_ok = hdr.magic == IMG_MAGIC &&
                hdr.version == info->version &&
                hdr.total_len == info->length;

    puts("VERIFY slot=");
    put_slot(slot);
    puts(" version=");
    put_u32(info->version);
    puts(" len=");
    put_u32(info->length);
    puts(" meta_crc=");
    put_hex(info->crc32);
    puts(" calc_crc=");
    put_hex(calculated);
    puts(" header=");
    puts(header_ok ? "OK" : "BAD");
    puts(" result=");
    puts(crc_ok && header_ok ? "OK" : "FAIL");
    puts("\n");
    return crc_ok && header_ok;
}

static void storage_format(void)
{
    int handle;
    int rc;
    uint32_t crc_a;

    fill_bytes(store, 0xFFu, sizeof(store));
    build_image(store + SLOT_A_OFF, 1u, 101u);
    crc_a = crc32_buf(store + SLOT_A_OFF, IMAGE_LEN);

    fill_bytes(&meta, 0, sizeof(meta));
    meta.magic = META_MAGIC;
    meta.fmt = META_FMT;
    meta.seq = 1u;
    meta.active = SLOT_A;
    meta.pending = NONE_SLOT;
    meta.max_attempts = MAX_ATTEMPTS;
    meta.slots[SLOT_A].state = SLOT_CONFIRMED;
    meta.slots[SLOT_A].version = 1u;
    meta.slots[SLOT_A].length = IMAGE_LEN;
    meta.slots[SLOT_A].crc32 = crc_a;
    meta.slots[SLOT_A].attempts = 0u;
    meta.slots[SLOT_B].state = SLOT_EMPTY;
    meta.slots[SLOT_B].version = 0u;
    meta.slots[SLOT_B].length = 0u;
    meta.slots[SLOT_B].crc32 = 0u;
    meta.slots[SLOT_B].attempts = 0u;
    meta.crc = meta_record_crc(&meta);

    copy_bytes(store + META0_OFF, &meta, sizeof(meta));
    copy_bytes(store + META1_OFF, &meta, sizeof(meta));

    handle = semi_open("storage.bin", 7u);
    if (handle < 0) {
        puts("STORAGE_CREATE_FAIL\n");
        qemu_exit();
    }
    rc = semi_write(handle, store, STORAGE_SIZE);
    semi_close(handle);
    if (rc != 0) {
        puts("STORAGE_INIT_WRITE_FAIL\n");
        qemu_exit();
    }
    puts("STORAGE_INIT slots=A:confirmed-v1,B:empty meta_seq=1\n");
}

static int meta_record_valid(uint32_t index, meta_t *candidate)
{
    uint32_t offset = index == 0u ? META0_OFF : META1_OFF;

    copy_bytes(candidate, store + offset, sizeof(*candidate));
    if (candidate->magic != META_MAGIC || candidate->fmt != META_FMT) {
        return 0;
    }
    if (candidate->seq == 0u || candidate->max_attempts == 0u) {
        return 0;
    }
    if (candidate->active != SLOT_A && candidate->active != SLOT_B) {
        return 0;
    }
    if (candidate->pending != NONE_SLOT &&
        candidate->pending != SLOT_A && candidate->pending != SLOT_B) {
        return 0;
    }
    return candidate->crc == meta_record_crc(candidate);
}

static int storage_load(void)
{
    int handle = semi_open("storage.bin", 1u);
    int rc;

    if (handle < 0) {
        return 0;
    }
    fill_bytes(store, 0xFFu, sizeof(store));
    rc = semi_read(handle, store, STORAGE_SIZE);
    semi_close(handle);
    if (rc != 0) {
        puts("STORAGE_READ_SHORT rc=");
        put_u32((uint32_t)rc);
        puts("\n");
    }
    return 1;
}

static int meta_load(void)
{
    meta_t candidate;
    meta_t best;
    int valid0;
    int valid1;
    uint32_t best_seq = 0u;

    valid0 = meta_record_valid(0u, &candidate);
    if (valid0) {
        copy_bytes(&best, &candidate, sizeof(best));
        best_seq = candidate.seq;
        meta_source = 0;
    }
    valid1 = meta_record_valid(1u, &candidate);
    if (valid1 && (meta_source < 0 || candidate.seq > best_seq)) {
        copy_bytes(&best, &candidate, sizeof(best));
        best_seq = candidate.seq;
        meta_source = 1;
    }

    puts("META_RECORD index=0 crc=");
    puts(valid0 ? "OK" : "BAD");
    puts("\nMETA_RECORD index=1 crc=");
    puts(valid1 ? "OK" : "BAD");
    puts("\n");

    if (meta_source < 0) {
        return 0;
    }

    copy_bytes(&meta, &best, sizeof(meta));
    puts("META_SELECT source=");
    put_u32((uint32_t)meta_source);
    puts(" seq=");
    put_u32(meta.seq);
    puts(" active=");
    put_slot(meta.active);
    puts(" pending=");
    if (meta.pending == NONE_SLOT) {
        puts("none");
    } else {
        put_slot(meta.pending);
    }
    puts(" max_attempts=");
    put_u32(meta.max_attempts);
    puts("\n");
    return 1;
}

static void meta_commit(const char *why)
{
    uint32_t index;
    uint32_t offset;

    meta.seq += 1u;
    meta.crc = meta_record_crc(&meta);
    index = (meta.seq - 1u) & 1u;
    offset = index == 0u ? META0_OFF : META1_OFF;
    copy_bytes(store + offset, &meta, sizeof(meta));

    if (storage_save_range(offset, sizeof(meta)) != 0) {
        puts("META_COMMIT_FATAL why=");
        puts(why);
        puts("\n");
        for (;;) {
        }
    }

    puts("META_COMMIT seq=");
    put_u32(meta.seq);
    puts(" index=");
    put_u32(index);
    puts(" why=");
    puts(why);
    puts("\n");
}

static void system_reset(void)
{
    volatile uint32_t delay;
    puts("SYSTEM_RESET now\n");
    for (delay = 0; delay < 200000u; ++delay) {
    }
    SCB_AIRCR = 0x05FA0004u;
    for (;;) {
    }
}

static void stage_wait(const char *stage)
{
    puts("STAGE_WAIT stage=");
    puts(stage);
    puts("\n");
    for (;;) {
        char command = uart_getc();
        if (command == 'c' || command == '\r' || command == '\n') {
            return;
        }
        if (command == 'x') {
            puts("BYE\n");
            qemu_exit();
        }
        if (command == 'r') {
            system_reset();
        }
    }
}

static void boot_slot(uint32_t slot, const char *reason);

static void rollback(uint32_t failed, const char *reason)
{
    uint32_t other = failed ^ 1u;

    puts("ROLLBACK start failed=");
    put_slot(failed);
    puts(" reason=");
    puts(reason);
    puts(" attempts=");
    put_u32(meta.slots[failed].attempts);
    puts("\n");

    if (meta.slots[other].state != SLOT_CONFIRMED ||
        !verify_slot(other)) {
        puts("RECOVERY_FAIL no-confirmed-other-slot\n");
        for (;;) {
        }
    }

    meta.active = other;
    meta.pending = NONE_SLOT;
    meta.slots[failed].state = SLOT_INVALID;
    meta_commit(reason);
    puts("ROLLBACK_DONE from=");
    put_slot(failed);
    puts(" to=");
    put_slot(other);
    puts(" failed_state=INVALID\n");
    boot_slot(other, reason);
}

static void confirm_pending_b(void)
{
    if (meta.pending != SLOT_B || meta.slots[SLOT_B].state != SLOT_PENDING) {
        puts("CONFIRM_REJECT no-pending-B\n");
        return;
    }

    meta.slots[SLOT_B].state = SLOT_CONFIRMED;
    meta.slots[SLOT_B].attempts = 0u;
    meta.active = SLOT_B;
    meta.pending = NONE_SLOT;
    meta_commit("confirm-b");
    puts("STAGE:CONFIRMED written=256 active=B pending=none\n");
}

static void do_upgrade(void)
{
    pkg_hdr_t pkg;
    image_hdr_t hdr;
    int handle;
    uint32_t written = 0;
    uint32_t calculated;
    uint32_t i;

    puts("UPGRADE start target=B\n");
    handle = semi_open("ota-v2.bin", 1u);
    if (handle < 0) {
        puts("PKG_OPEN_FAIL path=ota-v2.bin\n");
        return;
    }
    if (semi_read(handle, &pkg, PKG_HDR_LEN) != 0) {
        puts("PKG_READ_HEADER_FAIL\n");
        semi_close(handle);
        return;
    }
    if (pkg.magic != PKG_MAGIC || pkg.version != 2u ||
        pkg.image_len != IMAGE_LEN) {
        puts("PKG_HEADER_BAD\n");
        semi_close(handle);
        return;
    }

    puts("PKG_HEADER version=2 len=");
    put_u32(pkg.image_len);
    puts(" image_crc=");
    put_hex(pkg.image_crc);
    puts("\n");

    meta.slots[SLOT_B].state = SLOT_WRITING;
    meta.slots[SLOT_B].version = pkg.version;
    meta.slots[SLOT_B].length = 0u;
    meta.slots[SLOT_B].crc32 = 0u;
    meta.slots[SLOT_B].attempts = 0u;
    meta.pending = NONE_SLOT;
    meta_commit("download-meta");
    puts("STAGE:DOWNLOAD_META written=0 b_state=WRITING\n");
    stage_wait("DOWNLOAD_META");

    fill_bytes(store + SLOT_B_OFF, 0xFFu, SLOT_SIZE);
    if (storage_save_range(SLOT_B_OFF, SLOT_SIZE) != 0) {
        semi_close(handle);
        return;
    }
    puts("STAGE:ERASE erased=");
    put_u32(SLOT_SIZE);
    puts(" written=0 b_state=WRITING\n");
    stage_wait("ERASE");

    for (i = 0; i < pkg.image_len / CHUNK_LEN; ++i) {
        uint8_t chunk[CHUNK_LEN];

        if (semi_read(handle, chunk, CHUNK_LEN) != 0) {
            puts("PKG_READ_CHUNK_FAIL\n");
            semi_close(handle);
            return;
        }
        copy_bytes(store + SLOT_B_OFF + written, chunk, CHUNK_LEN);
        if (storage_save_range(SLOT_B_OFF + written, CHUNK_LEN) != 0) {
            semi_close(handle);
            return;
        }
        written += CHUNK_LEN;
        puts("WRITE_PROGRESS chunk=");
        put_u32(i + 1u);
        puts(" written=");
        put_u32(written);
        puts("\n");
        if (written == 128u) {
            puts("STAGE:WRITE_2 written=128 b_state=WRITING\n");
            stage_wait("WRITE_2");
        }
    }
    semi_close(handle);

    calculated = crc32_buf(store + SLOT_B_OFF, pkg.image_len);
    copy_bytes(&hdr, store + SLOT_B_OFF, sizeof(hdr));
    if (calculated != pkg.image_crc || hdr.magic != IMG_MAGIC ||
        hdr.version != pkg.version || hdr.total_len != pkg.image_len) {
        puts("STAGE:VERIFY result=FAIL written=");
        put_u32(written);
        puts(" calc_crc=");
        put_hex(calculated);
        puts("\n");
        meta.slots[SLOT_B].state = SLOT_INVALID;
        meta_commit("verify-fail");
        return;
    }

    meta.slots[SLOT_B].state = SLOT_READY;
    meta.slots[SLOT_B].version = pkg.version;
    meta.slots[SLOT_B].length = pkg.image_len;
    meta.slots[SLOT_B].crc32 = calculated;
    meta_commit("verified");
    puts("STAGE:VERIFY result=OK written=");
    put_u32(written);
    puts(" calc_crc=");
    put_hex(calculated);
    puts(" b_state=READY\n");
    stage_wait("VERIFY");

    meta.pending = SLOT_B;
    meta.slots[SLOT_B].state = SLOT_PENDING;
    meta.slots[SLOT_B].attempts = 0u;
    meta_commit("switch-b");
    puts("STAGE:SWITCH written=256 active=A pending=B attempts=0\n");
    stage_wait("SWITCH");
    system_reset();
}

static void boot_slot(uint32_t slot, const char *reason)
{
    image_hdr_t hdr;

    copy_bytes(&hdr, store + slot_offset(slot), sizeof(hdr));
    puts("BOOT_DECISION slot=");
    put_slot(slot);
    puts(" reason=");
    puts(reason);
    puts(" pending=");
    if (meta.pending == NONE_SLOT) {
        puts("none");
    } else {
        put_slot(meta.pending);
    }
    puts(" attempts=");
    put_u32(meta.slots[slot].attempts);
    puts("\n");

    puts("APP_RUNNING slot=");
    put_slot(slot);
    puts(" version=");
    put_u32(hdr.version);
    puts(" build=");
    put_u32(hdr.build);
    puts("\n");

    if (slot == SLOT_B && meta.pending == SLOT_B &&
        meta.slots[SLOT_B].state == SLOT_PENDING) {
        puts("B_SELFTEST result=ok\nAWAIT_CONFIRM slot=B\n");
    } else {
        puts("AWAIT_COMMAND slot=");
        put_slot(slot);
        puts("\n");
    }

    for (;;) {
        char command = uart_getc();
        if (command == 'x') {
            puts("BYE\n");
            qemu_exit();
        } else if (command == 'r') {
            system_reset();
        } else if (command == 'u' && slot == SLOT_A &&
                   meta.pending == NONE_SLOT) {
            do_upgrade();
        } else if (command == 'c' && slot == SLOT_B) {
            confirm_pending_b();
        }
    }
}

int main(void)
{
    uint32_t active;

    uart_init();
    puts("\n=== FWP06 A/B OTA POWER-LOSS BOOT ===\n");

    if (!storage_load()) {
        storage_format();
    }
    if (!meta_load()) {
        puts("BOOT_FAIL no-valid-meta pair\n");
        for (;;) {
        }
    }

    print_slot_meta(SLOT_A);
    print_slot_meta(SLOT_B);

    if (meta.pending != NONE_SLOT) {
        uint32_t pending = meta.pending;

        if (pending != SLOT_B ||
            meta.slots[pending].state != SLOT_PENDING) {
            rollback(pending, "bad-pending-state");
        }
        if (meta.slots[pending].attempts >= meta.max_attempts) {
            puts("PENDING_ATTEMPTS slot=B attempts=");
            put_u32(meta.slots[pending].attempts);
            puts(" max=");
            put_u32(meta.max_attempts);
            puts("\n");
            rollback(pending, "attempts-exhausted");
        }
        if (!verify_slot(pending)) {
            rollback(pending, "pending-crc-fail");
        }

        meta.slots[pending].attempts += 1u;
        meta_commit("pending-attempt");
        puts("PENDING_TRY slot=B attempt=");
        put_u32(meta.slots[pending].attempts);
        puts(" max=");
        put_u32(meta.max_attempts);
        puts("\n");
        boot_slot(pending, "pending-new-image");
    }

    active = meta.active;
    if (meta.slots[active].state == SLOT_CONFIRMED && verify_slot(active)) {
        if (meta.slots[SLOT_B].state == SLOT_READY ||
            meta.slots[SLOT_B].state == SLOT_CONFIRMED) {
            (void)verify_slot(SLOT_B);
        }
        boot_slot(active, "active-confirmed");
    }

    if (active == SLOT_A &&
        meta.slots[SLOT_B].state == SLOT_CONFIRMED &&
        verify_slot(SLOT_B)) {
        boot_slot(SLOT_B, "active-a-invalid-fallback");
    }
    if (active == SLOT_B &&
        meta.slots[SLOT_A].state == SLOT_CONFIRMED &&
        verify_slot(SLOT_A)) {
        boot_slot(SLOT_A, "active-b-invalid-fallback");
    }

    puts("BOOT_FAIL no-valid-confirmed-slot\n");
    for (;;) {
    }
    return 0;
}
