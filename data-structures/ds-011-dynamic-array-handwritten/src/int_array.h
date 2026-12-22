#ifndef DS011_INT_ARRAY_H
#define DS011_INT_ARRAY_H

#include <stddef.h>

typedef struct int_array int_array;

typedef enum da_status {
    DA_OK = 0,
    DA_ERR_NULL = -1,
    DA_ERR_INDEX = -2,
    DA_ERR_EMPTY = -3,
    DA_ERR_NOMEM = -4,
    DA_ERR_OVERFLOW = -5
} da_status;

/* out 在入口先被置为 NULL；initial_capacity 过大时返回 OVERFLOW。 */
da_status da_create(size_t initial_capacity, int_array **out);

/* 成功追加后 size 加一；容量不足时先扩容。 */
da_status da_push(int_array *a, int value);

/* index 必须满足 index < size；空闲槽位不能通过 get/set 访问。 */
da_status da_get(const int_array *a, size_t index, int *out);
da_status da_set(int_array *a, size_t index, int value);

/* 仅在非空时写出 out 并将 size 减一；pop 不缩小容量。 */
da_status da_pop(int_array *a, int *out);

/* 两个查询函数要求 a 非 NULL。 */
size_t da_size(const int_array *a);
size_t da_capacity(const int_array *a);

/* 释放缓冲区和句柄，并把调用者的指针置为 NULL；可重复调用。 */
void da_free(int_array **a);

#endif
