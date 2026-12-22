#ifndef CHUNKED_DEQUE_H
#define CHUNKED_DEQUE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define CD_CHUNK_SIZE 256u

/* 一个定长块：256 个 uint64_t，占 2048 字节 */
typedef struct cd_chunk {
    uint64_t data[CD_CHUNK_SIZE];
} cd_chunk;

/* 分块双端队列：中控数组 map 保存块指针，逻辑下标按块索引定位 */
typedef struct chunk_deque {
    cd_chunk **map;      /* 中控数组（map-of-chunks），每个槽指向一个块 */
    size_t map_cap;      /* 中控数组的指针槽总数 */
    size_t map_base;     /* 第一个已分配块在 map 中的下标 */
    size_t map_used;     /* 已分配块数 */
    size_t front_off;    /* 队头元素在 map[map_base] 块内的偏移 */
    size_t size;         /* 元素个数 */
    size_t map_grows;    /* 中控数组扩容次数（诊断） */
    size_t chunk_allocs; /* 块分配次数（诊断） */
    size_t chunk_frees;  /* 块释放次数（诊断） */
} chunk_deque;

void cd_init(chunk_deque *d);
void cd_destroy(chunk_deque *d);
int cd_push_front(chunk_deque *d, uint64_t v);
int cd_push_back(chunk_deque *d, uint64_t v);
int cd_pop_front(chunk_deque *d, uint64_t *out);
int cd_pop_back(chunk_deque *d, uint64_t *out);
size_t cd_size(const chunk_deque *d);
uint64_t cd_at(const chunk_deque *d, size_t i);
int cd_invariants(const chunk_deque *d);

#ifdef __cplusplus
}
#endif

#endif /* CHUNKED_DEQUE_H */
