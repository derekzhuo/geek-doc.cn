`timescale 1ns/1ps

// Cross-coupled NOR latch with intentionally unequal propagation delays.
// The delays make event ordering visible; they are not timing-signoff data.
module sr_latch_gate #(
    parameter Q_DELAY = 2,
    parameter QN_DELAY = 1
) (
    input  wire s,
    input  wire r,
    output wire q,
    output wire qn
);
    nor #(Q_DELAY)  u_q  (q,  s, qn);
    nor #(QN_DELAY) u_qn (qn, r, q);
endmodule
