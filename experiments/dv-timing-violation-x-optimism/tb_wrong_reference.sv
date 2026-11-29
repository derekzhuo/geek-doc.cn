`timescale 1ns/1ps

module tb_wrong_reference;
  reg clk = 1'b0;
  reg d = 1'b0;
  wire q;

  timing_capture #(.MODEL(1)) u_force_x (
    .clk(clk), .d(d), .q(q)
  );

  initial begin
    d = 1'b0;
    #5 clk = 1'b1;
    #4 clk = 1'b0;
    #4 d = 1'b1;
    #1 clk = 1'b1;
    #1;
    $display("WRONG_REFERENCE expects_q=1 observed_q=%b time=%0t", q, $time);
    if (q !== 1'b1) begin
      $fatal(1, "wrong deterministic reference rejected");
    end
    $display("UNEXPECTED_PASS wrong reference survived");
    $finish;
  end
endmodule
