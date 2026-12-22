#include "chunked_deque.h"

#include <stdlib.h>

static cd_chunk *cd_chunk_new(void) {
    return (cd_chunk *)malloc(sizeof(cd_chunk));
}

void cd_init(chunk_deque *d) {
    d->map = NULL;
    d->map_cap = 0;
    d->map_base = 0;
    d->map_used = 0;
    d->front_off = 0;
    d->size = 0;
    d->map_grows = 0;
    d->chunk_allocs = 0;
    d->chunk_frees = 0;
}

void cd_destroy(chunk_deque *d) {
    if (d->map != NULL) {
        for (size_t i = 0; i < d->map_used; i++) {
            free(d->map[d->map_base + i]);
        }
        free(d->map);
    }
    cd_init(d);
}

/*
 * 扩容中控数组：把已有块指针搬到新数组，并在前后各留出空位。
 * need_front / need_back 表示本次扩容必须腾出的前端或后端指针槽数。
 */
static int cd_grow_map(chunk_deque *d, size_t need_front, size_t need_back) {
    size_t new_cap = d->map_cap ? d->map_cap * 2 : 8;
    while (new_cap < d->map_used + need_front + need_back + 2) {
        new_cap *= 2;
    }
    cd_chunk **nm = (cd_chunk **)malloc(new_cap * sizeof(*nm));
    if (nm == NULL) {
        return 0;
    }
    size_t margin = (new_cap - d->map_used - need_front - need_back) / 2;
    size_t new_base = margin + need_front;
    for (size_t i = 0; i < d->map_used; i++) {
        nm[new_base + i] = d->map[d->map_base + i];
    }
    free(d->map);
    d->map = nm;
    d->map_cap = new_cap;
    d->map_base = (d->map_used == 0) ? new_cap / 2 : new_base;
    d->map_grows++;
    return 1;
}

int cd_push_back(chunk_deque *d, uint64_t v) {
    if (d->size == 0) {
        if (d->map_used != 0) {
            return 0;
        }
        if (d->map == NULL && !cd_grow_map(d, 0, 1)) {
            return 0;
        }
        cd_chunk *c = cd_chunk_new();
        if (c == NULL) {
            return 0;
        }
        d->map[d->map_base] = c;
        d->map_used = 1;
        d->front_off = CD_CHUNK_SIZE / 2;
        d->chunk_allocs++;
        c->data[d->front_off] = v;
        d->size = 1;
        return 1;
    }

    size_t pos = d->map_base * CD_CHUNK_SIZE + d->front_off + d->size;
    size_t b = pos / CD_CHUNK_SIZE;
    size_t o = pos % CD_CHUNK_SIZE;
    if (b >= d->map_base + d->map_used) {
        if (d->map_base + d->map_used >= d->map_cap) {
            if (!cd_grow_map(d, 0, 1)) {
                return 0;
            }
        }
        cd_chunk *c = cd_chunk_new();
        if (c == NULL) {
            return 0;
        }
        d->map[d->map_base + d->map_used] = c;
        d->map_used++;
        d->chunk_allocs++;
        b = d->map_base + d->map_used - 1;
        o = 0;
    }
    d->map[b]->data[o] = v;
    d->size++;
    return 1;
}

int cd_push_front(chunk_deque *d, uint64_t v) {
    if (d->size == 0) {
        if (d->map_used != 0) {
            return 0;
        }
        if (d->map == NULL && !cd_grow_map(d, 1, 0)) {
            return 0;
        }
        cd_chunk *c = cd_chunk_new();
        if (c == NULL) {
            return 0;
        }
        d->map[d->map_base] = c;
        d->map_used = 1;
        d->front_off = CD_CHUNK_SIZE / 2;
        d->chunk_allocs++;
        c->data[d->front_off] = v;
        d->size = 1;
        return 1;
    }

    if (d->front_off == 0) {
        int grown = 0;
        if (d->map_base == 0) {
            if (!cd_grow_map(d, 1, 0)) {
                return 0;
            }
            grown = 1;
        }
        cd_chunk *c = cd_chunk_new();
        if (c == NULL) {
            if (grown) {
                /* 扩容本身未改变元素，但 base 已移动；无需回退，下一次仍可继续用新 map */
            }
            return 0;
        }
        d->map_base--;
        d->map[d->map_base] = c;
        d->map_used++;
        d->chunk_allocs++;
        d->front_off = CD_CHUNK_SIZE - 1;
    } else {
        d->front_off--;
    }
    d->map[d->map_base]->data[d->front_off] = v;
    d->size++;
    return 1;
}

int cd_pop_front(chunk_deque *d, uint64_t *out) {
    if (d->size == 0) {
        return 0;
    }
    *out = d->map[d->map_base]->data[d->front_off];
    d->size--;
    if (d->size == 0) {
        free(d->map[d->map_base]);
        d->chunk_frees++;
        d->map_used = 0;
        d->front_off = 0;
        d->map_base = d->map_cap / 2;
        return 1;
    }
    d->front_off++;
    if (d->front_off == CD_CHUNK_SIZE) {
        free(d->map[d->map_base]);
        d->chunk_frees++;
        d->map_base++;
        d->map_used--;
        d->front_off = 0;
    }
    return 1;
}

int cd_pop_back(chunk_deque *d, uint64_t *out) {
    if (d->size == 0) {
        return 0;
    }
    size_t last = d->map_base * CD_CHUNK_SIZE + d->front_off + d->size - 1;
    size_t b = last / CD_CHUNK_SIZE;
    size_t o = last % CD_CHUNK_SIZE;
    *out = d->map[b]->data[o];
    d->size--;
    if (d->size == 0) {
        free(d->map[d->map_base]);
        d->chunk_frees++;
        d->map_used = 0;
        d->front_off = 0;
        d->map_base = d->map_cap / 2;
        return 1;
    }
    if (o == 0) {
        /* 尾块唯一的元素刚被弹出：块变空，立即归还 */
        free(d->map[b]);
        d->chunk_frees++;
        d->map_used--;
    }
    return 1;
}

size_t cd_size(const chunk_deque *d) {
    return d->size;
}

uint64_t cd_at(const chunk_deque *d, size_t i) {
    size_t pos = d->map_base * CD_CHUNK_SIZE + d->front_off + i;
    return d->map[pos / CD_CHUNK_SIZE]->data[pos % CD_CHUNK_SIZE];
}

int cd_invariants(const chunk_deque *d) {
    if (d->size == 0) {
        return d->map_used == 0 && d->front_off == 0;
    }
    if (d->map == NULL || d->map_used == 0 || d->map_base + d->map_used > d->map_cap) {
        return 0;
    }
    if (d->front_off >= CD_CHUNK_SIZE) {
        return 0;
    }
    for (size_t i = 0; i < d->map_used; i++) {
        if (d->map[d->map_base + i] == NULL) {
            return 0;
        }
    }
    size_t first_block = d->map_base;
    size_t last = d->map_base * CD_CHUNK_SIZE + d->front_off + d->size - 1;
    size_t last_block = last / CD_CHUNK_SIZE;
    if (last_block != d->map_base + d->map_used - 1) {
        return 0;
    }
    /* 首块是队头所在块；除首块外每个块都从偏移 0 开始放满（尾块可未满） */
    if (d->map_used > 1 && d->front_off > 0) {
        /* 首块可以不从 0 开始（push_front 只向左走），允许 front_off 任意 */
    }
    return first_block == d->map_base;
}
