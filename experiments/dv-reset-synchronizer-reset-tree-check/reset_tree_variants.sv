`timescale 1ps/1ps

module teaching_release_ff #(
    parameter time WINDOW_PS = 0
) (
    input  wire clk,
    input  wire rst_n,
    input  wire d,
    output reg  q
);
    time release_time = -1000000;

    always @(posedge rst_n)
        release_time = $time;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            q <= 1'b0;
        else if (($time - release_time) < WINDOW_PS)
            q <= 1'bx;
        else
            q <= d;
    end
endmodule

module reset_tree_direct (
    input wire clk,
    input wire rst_n,
    input wire d,
    output wire q
);
    teaching_release_ff #(.WINDOW_PS(2000)) u_out (
        .clk(clk), .rst_n(rst_n), .d(d), .q(q)
    );
endmodule

module reset_tree_one (
    input wire clk,
    input wire rst_n,
    input wire d,
    output wire q
);
    wire sync_q;
    teaching_release_ff #(.WINDOW_PS(2000)) u_sync (
        .clk(clk), .rst_n(rst_n), .d(d), .q(sync_q)
    );
    teaching_release_ff #(.WINDOW_PS(0)) u_out (
        .clk(clk), .rst_n(rst_n), .d(sync_q), .q(q)
    );
endmodule

module reset_tree_two (
    input wire clk,
    input wire rst_n,
    input wire d,
    output wire q
);
    wire sync_q;
`ifndef BUG_ONE_STAGE_ONLY
    wire meta_q;
`endif
    teaching_release_ff #(.WINDOW_PS(2000)) u_sync (
        .clk(clk), .rst_n(rst_n), .d(d), .q(sync_q)
    );
`ifndef BUG_ONE_STAGE_ONLY
    teaching_release_ff #(.WINDOW_PS(0)) u_meta (
        .clk(clk), .rst_n(rst_n), .d(sync_q), .q(meta_q)
    );
    teaching_release_ff #(.WINDOW_PS(0)) u_out (
        .clk(clk), .rst_n(rst_n), .d(meta_q), .q(q)
    );
`else
    teaching_release_ff #(.WINDOW_PS(0)) u_out (
        .clk(clk), .rst_n(rst_n), .d(sync_q), .q(q)
    );
`endif
endmodule
