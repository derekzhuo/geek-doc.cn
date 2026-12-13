module alu #(parameter W = 8) (
  input  logic          clk,
  input  logic          rst_n,
  input  logic [7:0]    op,
  input  logic [W-1:0]  a,
  input  logic [W-1:0]  b,
  output logic [W-1:0]  y,
  output logic          zero
);
  import types_pkg::ALU_OP_ADD;
  import types_pkg::ALU_OP_XOR;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      y    <= '0;
      zero <= 1'b0;
    end else begin
      case (op)
        ALU_OP_ADD: y <= a + b;
        ALU_OP_XOR: y <= a ^ b;
        default:    y <= a & b;
      endcase
      zero <= (y == '0);
    end
  end
endmodule
