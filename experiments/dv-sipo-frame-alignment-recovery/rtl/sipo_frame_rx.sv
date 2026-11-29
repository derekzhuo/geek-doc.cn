`timescale 1ns/1ps

module sipo_frame_rx #(
    parameter DROP_START_ON_FIRST_ONE = 1'b0
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       input_valid,
    input  wire       frame_start,
    input  wire       data_in,
    output reg        frame_valid,
    output reg  [7:0] frame_data
);
    reg [7:0] shift_reg;
    reg [3:0] bit_count;
    reg       receiving;
    wire      start_used;

    // The injected defect loses a start marker when the first payload bit is 1.
    assign start_used = frame_start &&
                        !(DROP_START_ON_FIRST_ONE && data_in);

    always @(posedge clk) begin
        if (!rst_n) begin
            shift_reg  <= 8'h00;
            bit_count  <= 4'd0;
            receiving  <= 1'b0;
            frame_valid <= 1'b0;
            frame_data <= 8'h00;
        end else begin
            frame_valid <= 1'b0;
            if (input_valid) begin
                if (start_used) begin
                    // start and the first payload bit share one accepted cycle.
                    shift_reg <= {7'b0, data_in};
                    bit_count <= 4'd1;
                    receiving <= 1'b1;
                end else if (receiving) begin
                    if (bit_count == 4'd7) begin
                        frame_data  <= {data_in, shift_reg[6:0]};
                        frame_valid <= 1'b1;
                        receiving   <= 1'b0;
                        bit_count   <= 4'd0;
                    end else begin
                        shift_reg[bit_count] <= data_in;
                        bit_count <= bit_count + 1'b1;
                    end
                end
            end
        end
    end
endmodule
