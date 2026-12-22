#ifndef RING_BUFFER_H
#define RING_BUFFER_H

#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>

/* 状态码：0 成功，负数为失败，不修改输入状态 */
typedef enum {
    RB_OK = 0,
    RB_ERR_NULL = -1,
    RB_ERR_INVALID = -2,
    RB_ERR_FULL = -3,
    RB_ERR_EMPTY = -4,
    RB_ERR_NOMEM = -5
} rb_status;

/* 满时策略：拒绝新元素，或覆盖最旧元素 */
typedef enum {
    RB_REJECT = 0,
    RB_OVERWRITE = 1
} rb_policy;

/* 计数法的环：head 指向最旧，tail 指向下一个写入槽，count 记录元素数 */
typedef struct {
    uint32_t *buf;
    size_t cap;
    size_t mask;
    size_t head;
    size_t tail;
    size_t count;
} rb_count;

/* 留空法（空一格）的环：始终保留一个空槽，用 head == tail 判空 */
typedef struct {
    uint32_t *buf;
    size_t cap;
    size_t mask;
    size_t head;
    size_t tail;
} rb_slot;

/* 单生产者单消费者环：缓冲区由调用者提供，容量必须是 2 的幂且 ≥ 2 */
typedef struct {
    uint32_t *buf;
    size_t cap;
    size_t mask;
    _Atomic size_t head;
    _Atomic size_t tail;
} rb_spsc;

rb_status rbspsc_init(rb_spsc *q, uint32_t *buf, size_t cap);
rb_status rbspsc_push(rb_spsc *q, uint32_t value);
rb_status rbspsc_pop(rb_spsc *q, uint32_t *out);
size_t rbspsc_size(const rb_spsc *q);

rb_status rbc_init(rb_count *rb, size_t cap);
void rbc_free(rb_count *rb);
rb_status rbc_push(rb_count *rb, uint32_t value, rb_policy policy);
rb_status rbc_pop(rb_count *rb, uint32_t *out);
size_t rbc_size(const rb_count *rb);
size_t rbc_capacity(const rb_count *rb);
int rbc_empty(const rb_count *rb);
int rbc_full(const rb_count *rb);

rb_status rbs_init(rb_slot *rb, size_t cap);
void rbs_free(rb_slot *rb);
rb_status rbs_push(rb_slot *rb, uint32_t value, rb_policy policy);
rb_status rbs_pop(rb_slot *rb, uint32_t *out);
size_t rbs_size(const rb_slot *rb);
size_t rbs_capacity(const rb_slot *rb);
size_t rbs_usable(const rb_slot *rb);
int rbs_empty(const rb_slot *rb);
int rbs_full(const rb_slot *rb);

int rb_is_power_of_two(size_t n);

#endif
