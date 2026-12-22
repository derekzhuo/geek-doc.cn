#include "ring_buffer.h"

#include <stdlib.h>

int rb_is_power_of_two(size_t n) {
    return n != 0 && (n & (n - 1)) == 0;
}

static rb_status rb_alloc(uint32_t **buf, size_t cap) {
    if (cap == 0 || !rb_is_power_of_two(cap)) {
        return RB_ERR_INVALID;
    }
    if (cap > SIZE_MAX / sizeof(uint32_t)) {
        return RB_ERR_INVALID;
    }
    uint32_t *p = calloc(cap, sizeof(uint32_t));
    if (p == NULL) {
        return RB_ERR_NOMEM;
    }
    *buf = p;
    return RB_OK;
}

/* ---------------- 计数法：head / tail / count ---------------- */

rb_status rbc_init(rb_count *rb, size_t cap) {
    if (rb == NULL) {
        return RB_ERR_NULL;
    }
    rb->buf = NULL;
    rb->cap = 0;
    rb->mask = 0;
    rb->head = 0;
    rb->tail = 0;
    rb->count = 0;
    uint32_t *buf = NULL;
    rb_status st = rb_alloc(&buf, cap);
    if (st != RB_OK) {
        return st;
    }
    rb->buf = buf;
    rb->cap = cap;
    rb->mask = cap - 1;
    return RB_OK;
}

void rbc_free(rb_count *rb) {
    if (rb == NULL) {
        return;
    }
    free(rb->buf);
    rb->buf = NULL;
    rb->cap = 0;
    rb->mask = 0;
    rb->head = 0;
    rb->tail = 0;
    rb->count = 0;
}

size_t rbc_size(const rb_count *rb) {
    return rb == NULL ? 0 : rb->count;
}

size_t rbc_capacity(const rb_count *rb) {
    return rb == NULL ? 0 : rb->cap;
}

int rbc_empty(const rb_count *rb) {
    return rb == NULL || rb->count == 0;
}

int rbc_full(const rb_count *rb) {
    return rb != NULL && rb->count == rb->cap && rb->cap != 0;
}

rb_status rbc_push(rb_count *rb, uint32_t value, rb_policy policy) {
    if (rb == NULL || rb->buf == NULL) {
        return RB_ERR_NULL;
    }
    if (rb->count == rb->cap) {
        if (policy == RB_REJECT) {
            return RB_ERR_FULL;
        }
        /* 覆盖模式：先让最旧元素出队，count 不变，再占用 tail 槽 */
        rb->head = (rb->head + 1) & rb->mask;
        rb->buf[rb->tail] = value;
        rb->tail = (rb->tail + 1) & rb->mask;
        return RB_OK;
    }
    rb->buf[rb->tail] = value;
    rb->tail = (rb->tail + 1) & rb->mask;
    rb->count++;
    return RB_OK;
}

rb_status rbc_pop(rb_count *rb, uint32_t *out) {
    if (rb == NULL || out == NULL || rb->buf == NULL) {
        return RB_ERR_NULL;
    }
    if (rb->count == 0) {
        return RB_ERR_EMPTY;
    }
    *out = rb->buf[rb->head];
    rb->head = (rb->head + 1) & rb->mask;
    rb->count--;
    return RB_OK;
}

/* ---------------- 留空法：空一格，不用 count ---------------- */

rb_status rbs_init(rb_slot *rb, size_t cap) {
    if (rb == NULL) {
        return RB_ERR_NULL;
    }
    rb->buf = NULL;
    rb->cap = 0;
    rb->mask = 0;
    rb->head = 0;
    rb->tail = 0;
    if (cap < 2) {
        return RB_ERR_INVALID;
    }
    uint32_t *buf = NULL;
    rb_status st = rb_alloc(&buf, cap);
    if (st != RB_OK) {
        return st;
    }
    rb->buf = buf;
    rb->cap = cap;
    rb->mask = cap - 1;
    return RB_OK;
}

void rbs_free(rb_slot *rb) {
    if (rb == NULL) {
        return;
    }
    free(rb->buf);
    rb->buf = NULL;
    rb->cap = 0;
    rb->mask = 0;
    rb->head = 0;
    rb->tail = 0;
}

size_t rbs_capacity(const rb_slot *rb) {
    return rb == NULL ? 0 : rb->cap;
}

size_t rbs_usable(const rb_slot *rb) {
    return rb == NULL || rb->cap == 0 ? 0 : rb->cap - 1;
}

size_t rbs_size(const rb_slot *rb) {
    if (rb == NULL || rb->buf == NULL) {
        return 0;
    }
    return (rb->tail - rb->head) & rb->mask;
}

int rbs_empty(const rb_slot *rb) {
    return rb == NULL || rb->head == rb->tail;
}

int rbs_full(const rb_slot *rb) {
    if (rb == NULL || rb->buf == NULL) {
        return 0;
    }
    return ((rb->tail + 1) & rb->mask) == rb->head;
}

rb_status rbs_push(rb_slot *rb, uint32_t value, rb_policy policy) {
    if (rb == NULL || rb->buf == NULL) {
        return RB_ERR_NULL;
    }
    if (rbs_full(rb)) {
        if (policy == RB_REJECT) {
            return RB_ERR_FULL;
        }
        /* 覆盖模式：head 前移一格，腾出的槽就是 tail 的位置 */
        rb->head = (rb->head + 1) & rb->mask;
    }
    rb->buf[rb->tail] = value;
    rb->tail = (rb->tail + 1) & rb->mask;
    return RB_OK;
}

rb_status rbs_pop(rb_slot *rb, uint32_t *out) {
    if (rb == NULL || out == NULL || rb->buf == NULL) {
        return RB_ERR_NULL;
    }
    if (rb->head == rb->tail) {
        return RB_ERR_EMPTY;
    }
    *out = rb->buf[rb->head];
    rb->head = (rb->head + 1) & rb->mask;
    return RB_OK;
}

/* ---------------- SPSC：生产端写 tail，消费端写 head ---------------- */

rb_status rbspsc_init(rb_spsc *q, uint32_t *buf, size_t cap) {
    if (q == NULL || buf == NULL) {
        return RB_ERR_NULL;
    }
    if (cap < 2 || !rb_is_power_of_two(cap)) {
        return RB_ERR_INVALID;
    }
    q->buf = buf;
    q->cap = cap;
    q->mask = cap - 1;
    atomic_init(&q->head, 0);
    atomic_init(&q->tail, 0);
    return RB_OK;
}

size_t rbspsc_size(const rb_spsc *q) {
    if (q == NULL || q->buf == NULL) {
        return 0;
    }
    size_t head = atomic_load_explicit(&q->head, memory_order_acquire);
    size_t tail = atomic_load_explicit(&q->tail, memory_order_acquire);
    return (tail - head) & q->mask;
}

rb_status rbspsc_push(rb_spsc *q, uint32_t value) {
    if (q == NULL || q->buf == NULL) {
        return RB_ERR_NULL;
    }
    size_t tail = atomic_load_explicit(&q->tail, memory_order_relaxed);
    size_t next = (tail + 1) & q->mask;
    size_t head = atomic_load_explicit(&q->head, memory_order_acquire);
    if (next == head) {
        return RB_ERR_FULL;
    }
    q->buf[tail] = value;
    atomic_store_explicit(&q->tail, next, memory_order_release);
    return RB_OK;
}

rb_status rbspsc_pop(rb_spsc *q, uint32_t *out) {
    if (q == NULL || out == NULL || q->buf == NULL) {
        return RB_ERR_NULL;
    }
    size_t head = atomic_load_explicit(&q->head, memory_order_relaxed);
    size_t tail = atomic_load_explicit(&q->tail, memory_order_acquire);
    if (head == tail) {
        return RB_ERR_EMPTY;
    }
    *out = q->buf[head];
    atomic_store_explicit(&q->head, (head + 1) & q->mask, memory_order_release);
    return RB_OK;
}
