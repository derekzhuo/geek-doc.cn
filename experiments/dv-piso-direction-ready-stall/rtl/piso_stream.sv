`timescale 1ns/1ps

module piso_stream #(
    parameter int WIDTH     = 8,
    parameter int LSB_FIRST = 0,
    parameter int FAULT_MODE = 0
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic             in_valid,
    output logic             in_ready,
    input  logic [WIDTH-1:0] in_data,
    output logic             out_valid,
    input  logic             out_ready,
    output logic             out_bit
);

    logic [WIDTH-1:0] shift_reg;
    logic [$clog2(WIDTH+1)-1:0] bits_left;
    logic busy;
    logic last_accept;

    assign out_valid = busy;
    assign last_accept = busy && out_ready && (bits_left == 1);
    assign in_ready = !busy || last_accept;

    initial begin
        if (WIDTH < 2)
            $fatal(1, "WIDTH must be at least 2, got %0d", WIDTH);
        if (LSB_FIRST != 0 && LSB_FIRST != 1)
            $fatal(1, "LSB_FIRST must be 0 or 1, got %0d", LSB_FIRST);
    end

    generate
        if (LSB_FIRST ^ (FAULT_MODE == 2)) begin : g_lsb
            assign out_bit = shift_reg[0];
        end else begin : g_msb
            assign out_bit = shift_reg[WIDTH-1];
        end
    endgenerate

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            shift_reg <= '0;
            bits_left <= '0;
            busy      <= 1'b0;
        end else if (!busy) begin
            if (in_valid && in_ready) begin
                shift_reg <= in_data;
                bits_left <= WIDTH;
                busy      <= 1'b1;
            end
        end else if (out_valid && (out_ready || (FAULT_MODE == 1 && !out_ready))) begin
            if (bits_left == 1) begin
                if (in_valid && in_ready) begin
                    shift_reg <= in_data;
                    bits_left <= WIDTH;
                    busy      <= 1'b1;
                end else begin
                    bits_left <= '0;
                    busy      <= 1'b0;
                end
            end else begin
                if (LSB_FIRST)
                    shift_reg <= {1'b0, shift_reg[WIDTH-1:1]};
                else
                    shift_reg <= {shift_reg[WIDTH-2:0], 1'b0};
                bits_left <= bits_left - 1'b1;
            end
        end
    end

endmodule
