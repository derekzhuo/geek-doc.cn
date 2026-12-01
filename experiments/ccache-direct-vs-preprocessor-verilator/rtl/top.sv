// Top module: instantiates ALU, register file, FIFO and control FSM.
module top (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        go,
    input  logic [31:0] a,
    input  logic [31:0] b,
    input  logic [2:0]  op,
    input  logic        we,
    input  logic [3:0]  waddr,
    input  logic [3:0]  raddr,
    input  logic        wr_en,
    input  logic        rd_en,
    input  logic        done_phase,
    output logic [31:0] alu_y,
    output logic        alu_z,
    output logic [31:0] rf_rdata,
    output logic [31:0] fifo_rdata,
    output logic        fifo_full,
    output logic        fifo_empty,
    output logic        phase_load,
    output logic        phase_run,
    output logic        phase_done
);
    mod_alu u_alu (
        .a(a), .b(b), .op(op), .y(alu_y), .z(alu_z)
    );

    mod_regfile u_regfile (
        .clk(clk), .rst_n(rst_n), .we(we),
        .waddr(waddr), .wdata(alu_y),
        .raddr(raddr), .rdata(rf_rdata)
    );

    mod_fifo u_fifo (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .wr_data(alu_y),
        .rd_en(rd_en), .rd_data(fifo_rdata),
        .full(fifo_full), .empty(fifo_empty)
    );

    mod_ctrl u_ctrl (
        .clk(clk), .rst_n(rst_n), .go(go), .done_phase(done_phase),
        .phase_load(phase_load), .phase_run(phase_run),
        .phase_done(phase_done)
    );
endmodule
