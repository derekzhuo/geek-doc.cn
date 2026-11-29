`timescale 1ns/1ps

module shift_delay_line #(
    parameter integer N = 4
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        en,
    input  wire        bypass,
    input  wire [31:0] din,
    output wire [31:0] dout,
    output wire        dout_valid
);
    reg [31:0] data_pipe [0:N-1];
    reg        valid_pipe [0:N-1];
    integer i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < N; i = i + 1) begin
                data_pipe[i] <= 32'd0;
                valid_pipe[i] <= 1'b0;
            end
        end else if (bypass) begin
            for (i = 0; i < N; i = i + 1) begin
                data_pipe[i] <= 32'd0;
                valid_pipe[i] <= 1'b0;
            end
        end
`ifdef BUG_IGNORE_ENABLE
        else begin
`else
        else if (en) begin
`endif
            data_pipe[0] <= din;
            valid_pipe[0] <= 1'b1;
            for (i = 1; i < N; i = i + 1) begin
                data_pipe[i] <= data_pipe[i-1];
                valid_pipe[i] <= valid_pipe[i-1];
            end
        end
    end

    assign dout = !rst_n ? 32'd0 : (bypass ? din : data_pipe[N-1]);
    assign dout_valid = rst_n && (bypass || valid_pipe[N-1]);
endmodule
