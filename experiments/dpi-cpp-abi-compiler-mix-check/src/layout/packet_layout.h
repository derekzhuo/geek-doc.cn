#ifndef PACKET_LAYOUT_H
#define PACKET_LAYOUT_H

#include <stdint.h>

/*
 * 布局漂移实验用头文件。run.sh 会在 v1/v2 两个版本之间切换：
 *   v1: { uint32_t id; uint32_t len; }                 sizeof = 8
 *   v2: { uint32_t id; uint32_t flags; uint32_t len; } sizeof = 12
 * 生产者对象若不随头文件全量重编，就会带着旧布局与新消费者链接到一起。
 */
#ifndef PACKET_LAYOUT_VERSION
#define PACKET_LAYOUT_VERSION 2
#endif

typedef struct Packet {
    uint32_t id;
#if PACKET_LAYOUT_VERSION == 1
    uint32_t len;
#else
    uint32_t flags;
    uint32_t len;
#endif
} Packet;

#endif
