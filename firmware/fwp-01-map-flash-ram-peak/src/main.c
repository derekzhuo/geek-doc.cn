#include "fwp_types.h"

#include "board_uart.h"
#include "diagnostics.h"
#include "metrics.h"
#include "protocol.h"
#include "support.h"

#ifndef BUILD_LABEL
#define BUILD_LABEL "unknown"
#endif

extern uint32_t _ebss;
extern uint32_t _estack;

static uint32_t bss_canary;

int main(void)
{
    uint32_t metric_value;
    uint32_t extra_value;
    uint32_t protocol_value;
    uint32_t diag_value;
    const uint8_t *glyph;
    uint16_t glyph_checksum;

    uart_puts("\nmap memory lab start\n");
    uart_puts("build=" BUILD_LABEL "\n");
    uart_puts("bss_canary=");
    uart_put_hex32(bss_canary);
    uart_puts("\ndata_values=");
    uart_put_hex32(metrics_scale);
    uart_putc(',');
    uart_put_hex32(diag_enabled);
    uart_putc(',');
    uart_put_hex32(protocol_address);
    uart_puts("\n");

    metrics_init();
    diagnostics_init();
    protocol_init();

    metric_value = metrics_process(11u);
    extra_value = metrics_extra_lookup(3u);
    protocol_value = protocol_build(metric_value ^ extra_value);
    diag_value = diagnostics_record(protocol_value);
    diag_value = diagnostics_snapshot(diag_value);

    glyph = font_glyph('A');
    glyph_checksum = checksum_fletcher16(glyph, 16u);

    uart_puts("metrics=0x");
    uart_put_hex32(metric_value);
    uart_puts(" extra=0x");
    uart_put_hex32(extra_value);
    uart_puts("\nprotocol=0x");
    uart_put_hex32(protocol_value);
    uart_puts(" diag=0x");
    uart_put_hex32(diag_value);
    uart_puts("\nglyph_checksum=0x");
    uart_put_hex32(glyph_checksum);
    uart_puts("\nbss_end=0x");
    uart_put_hex32((uint32_t)&_ebss);
    uart_puts(" stack_top=0x");
    uart_put_hex32((uint32_t)&_estack);
    uart_puts("\nDONE\n");

    qemu_exit();
    return 0;
}
