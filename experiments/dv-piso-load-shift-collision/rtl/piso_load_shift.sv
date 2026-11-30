`timescale 1ns/1ps

module piso_load_shift #(
  parameter FAULT_EMPTY_START = 0
) (
  input  logic       clk,
  input  logic       rst_n,
  input  logic       load,
  input  logic       shift,
  input  logic [7:0] parallel_in,
  output logic       serial_out,
  output logic       valid
);
  logic [7:0] shift_reg;
  logic [3:0] bit_index;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      shift_reg  <= 8'h00;
      bit_index  <= 4'd0;
      serial_out <= 1'b0;
      valid      <= 1'b0;
    end else if (load) begin
      shift_reg  <= {parallel_in[6:0], 1'b0};
      bit_index  <= 4'd0;
      serial_out <= parallel_in[7];
      valid      <= 1'b1;
    end else if (shift) begin
      if (valid) begin
        if (bit_index < 4'd7) begin
          serial_out <= shift_reg[7];
          shift_reg  <= {shift_reg[6:0], 1'b0};
          bit_index  <= bit_index + 1'b1;
        end else begin
          valid <= 1'b0;
        end
      end else if (FAULT_EMPTY_START != 0) begin
        shift_reg  <= {shift_reg[6:0], 1'b0};
        bit_index  <= 4'd0;
        serial_out <= shift_reg[7];
        valid      <= 1'b1;
      end
    end
  end
endmodule
