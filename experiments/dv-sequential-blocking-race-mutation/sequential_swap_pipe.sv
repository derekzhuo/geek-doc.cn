`timescale 1ns/1ps

module sequential_swap_pipe (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       en,
    input  logic [7:0] din_a,
    input  logic [7:0] din_b,
    output logic [7:0] swap_a,
    output logic [7:0] swap_b,
    output logic [7:0] pipe1,
    output logic [7:0] pipe2,
    input  logic       race_source,
    output logic       race_q
);
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            swap_a <= 8'h12;
            swap_b <= 8'h34;
            pipe1  <= 8'h00;
            pipe2  <= 8'h00;
        end else if (en) begin
`ifdef BUG_BLOCKING_ORDER
            // 故障：后一条阻塞赋值读到本条刚写入的新值。
            swap_a = swap_b;
            swap_b = swap_a;
            pipe1  = din_a;
            pipe2  = pipe1;
`else
            // 正确：四个右端都在本沿更新前取旧值。
            swap_a <= swap_b;
            swap_b <= swap_a;
            pipe1  <= din_a;
            pipe2  <= pipe1;
`endif
        end
    end

    // 独立的一位寄存器，仅用于观察 TB 同沿驱动与 DUT 采样。
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            race_q <= 1'b0;
        else
            race_q <= race_source;
    end
endmodule
