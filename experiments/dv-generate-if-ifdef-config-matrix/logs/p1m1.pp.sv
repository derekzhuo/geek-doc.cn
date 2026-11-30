`timescale 1ns/1ps

module xor_core (
  input  wire [7:0] a,
  input  wire [7:0] b,
  output wire [7:0] y
);
  assign y = a ^ b;
  initial $display("ELAB_CORE path=%m kind=xor");
endmodule

module add_core (
  input  wire [7:0] a,
  input  wire [7:0] b,
  output wire [7:0] y
);
  assign y = a + b;
  initial $display("ELAB_CORE path=%m kind=add");
endmodule

module config_top #(
  parameter integer USE_ADD = 0
) (
  input  wire [7:0] a,
  input  wire [7:0] b,
  output wire [7:0] y
);

  wire [7:0] selected_a = a & 8'h0f;
  initial $display("PREPROCESS_MASK enabled=1");








  generate
    if (USE_ADD != 0) begin : g_add
      add_core u_core (.a(selected_a), .b(b), .y(y));
    end else begin : g_xor
      xor_core u_core (.a(selected_a), .b(b), .y(y));
    end
  endgenerate

endmodule
`timescale 1ns/1ps

module tb_config;
  parameter integer USE_ADD = 0;
  reg [7:0] a;
  reg [7:0] b;
  wire [7:0] y;
  integer fd;
  reg [1023:0] output_path;

  config_top #(.USE_ADD(USE_ADD)) dut (.a(a), .b(b), .y(y));

  task record_vector(input [7:0] next_a, input [7:0] next_b);
    begin
      a = next_a;
      b = next_b;
      #1;
      $fdisplay(fd, "%02x,%02x,%02x", a, b, y);
    end
  endtask

  initial begin
    if (!$value$plusargs("OUT=%s", output_path)) begin
      $display("FATAL missing +OUT=<csv>");
      $fatal(1);
    end
    fd = $fopen(output_path, "w");
    if (fd == 0) begin
      $display("FATAL cannot open output");
      $fatal(1);
    end
    $fdisplay(fd, "a,b,y");
    record_vector(8'ha5, 8'h0f);
    record_vector(8'h3c, 8'h05);
    record_vector(8'hff, 8'h01);
    record_vector(8'h10, 8'h20);
    $fclose(fd);
    $display("SIM_DONE use_add=%0d", USE_ADD);
    $finish;
  end
endmodule
