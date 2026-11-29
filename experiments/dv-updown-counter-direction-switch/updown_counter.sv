`timescale 1ns/1ps

module updown_counter #(
    parameter integer WIDTH = 4,
    parameter integer SATURATE = 0
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic             en,
    input  logic             dir_up,
    output logic [WIDTH-1:0] count
);
    localparam logic [WIDTH-1:0] MAX_COUNT = {WIDTH{1'b1}};

`ifdef BUG_SATURATION_STICKS_ON_REVERSE
    // Fault: one outward saturation event incorrectly blocks the next reverse edge.
    logic fault_clamped;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            fault_clamped <= 1'b0;
        else if (en)
            fault_clamped <= (dir_up && (count == MAX_COUNT)) ||
                             (!dir_up && (count == '0));
        else
            fault_clamped <= 1'b0;
    end
`endif

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= '0;
        end else if (en) begin
`ifdef BUG_SATURATION_STICKS_ON_REVERSE
            if ((SATURATE != 0) && fault_clamped) begin
                count <= count;
            end else
`endif
            if (dir_up) begin
                if (count == MAX_COUNT) begin
                    if (SATURATE == 0)
                        count <= '0;
                    else
                        count <= count;
                end else begin
                    count <= count + 1'b1;
                end
            end else begin
                if (count == '0) begin
                    if (SATURATE == 0)
                        count <= MAX_COUNT;
                    else
                        count <= count;
                end else begin
                    count <= count - 1'b1;
                end
            end
        end
    end
endmodule
