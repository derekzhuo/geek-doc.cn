`timescale 1ns/1ps

module sr_latch (
    input  wire s,
    input  wire r,
    output wire q,
    output wire qn
);
    nor #1 g_q (q, r, qn);

`ifdef FAULT_QN_STUCK
    // 故障注入：QN 被固定为 0，复位后的互补关系必然被破坏。
    assign qn = 1'b0;
`else
    nor #1 g_qn (qn, s, q);
`endif
endmodule
