`timescale 1ns/1ps

module expression_matrix_tb;
  logic signed [3:0] s4a, s4b;
  logic        [3:0] u4a, u4b;
  logic signed [7:0] s8a, s8b;
  logic        [7:0] u8a, u8b;

  logic signed [3:0] native4s;
  logic        [3:0] native4u;
  logic signed [7:0] native8s;
  logic        [7:0] native8u;
  logic signed [15:0] wide16s;
  logic        [15:0] wide16u;
  logic        [15:0] self16;
  integer observations;

  task automatic emit;
    input string family;
    input integer index;
    input integer aw;
    input integer bw;
    input integer as;
    input integer bs;
    input logic [7:0] a;
    input logic [7:0] b;
    input logic [15:0] native_value;
    input logic [15:0] wide_value;
    input logic [15:0] self_value;
    begin
      $display("OBS id=%0s_%0d family=%0s aw=%0d bw=%0d as=%0d bs=%0d a=%0h b=%0h native=%0h wide=%0h self=%0h",
               family, index, family, aw, bw, as, bs,
               a & ((1 << aw) - 1), b & ((1 << bw) - 1),
               native_value & ((1 << ((aw > bw) ? aw : bw)) - 1),
               wide_value, self_value);
      observations = observations + 1;
    end
  endtask

  task automatic run_ss4(input integer index, input logic signed [3:0] a, b);
    begin
      s4a = a; s4b = b;
      native4s = s4a + s4b;
      wide16s = s4a + s4b;
      self16 = {12'b0, (s4a + s4b)};
      emit("ss4", index, 4, 4, 1, 1, a, b, native4s, wide16s, self16);
    end
  endtask

  task automatic run_uu4(input integer index, input logic [3:0] a, b);
    begin
      u4a = a; u4b = b;
      native4u = u4a + u4b;
      wide16u = u4a + u4b;
      self16 = {12'b0, (u4a + u4b)};
      emit("uu4", index, 4, 4, 0, 0, a, b, native4u, wide16u, self16);
    end
  endtask

  task automatic run_ss8(input integer index, input logic signed [7:0] a, b);
    begin
      s8a = a; s8b = b;
      native8s = s8a + s8b;
      wide16s = s8a + s8b;
      self16 = {8'b0, (s8a + s8b)};
      emit("ss8", index, 8, 8, 1, 1, a, b, native8s, wide16s, self16);
    end
  endtask

  task automatic run_uu8(input integer index, input logic [7:0] a, b);
    begin
      u8a = a; u8b = b;
      native8u = u8a + u8b;
      wide16u = u8a + u8b;
      self16 = {8'b0, (u8a + u8b)};
      emit("uu8", index, 8, 8, 0, 0, a, b, native8u, wide16u, self16);
    end
  endtask

  task automatic run_ss48(input integer index, input logic signed [3:0] a,
                          input logic signed [7:0] b);
    begin
      s4a = a; s8b = b;
      native8s = s4a + s8b;
      wide16s = s4a + s8b;
      self16 = {8'b0, (s4a + s8b)};
      emit("ss48", index, 4, 8, 1, 1, a, b, native8s, wide16s, self16);
    end
  endtask

  task automatic run_ss84(input integer index, input logic signed [7:0] a,
                          input logic signed [3:0] b);
    begin
      s8a = a; s4b = b;
      native8s = s8a + s4b;
      wide16s = s8a + s4b;
      self16 = {8'b0, (s8a + s4b)};
      emit("ss84", index, 8, 4, 1, 1, a, b, native8s, wide16s, self16);
    end
  endtask

  task automatic run_uu48(input integer index, input logic [3:0] a,
                          input logic [7:0] b);
    begin
      u4a = a; u8b = b;
      native8u = u4a + u8b;
      wide16u = u4a + u8b;
      self16 = {8'b0, (u4a + u8b)};
      emit("uu48", index, 4, 8, 0, 0, a, b, native8u, wide16u, self16);
    end
  endtask

  task automatic run_uu84(input integer index, input logic [7:0] a,
                          input logic [3:0] b);
    begin
      u8a = a; u4b = b;
      native8u = u8a + u4b;
      wide16u = u8a + u4b;
      self16 = {8'b0, (u8a + u4b)};
      emit("uu84", index, 8, 4, 0, 0, a, b, native8u, wide16u, self16);
    end
  endtask

  task automatic run_su4(input integer index, input logic signed [3:0] a,
                         input logic [3:0] b);
    begin
      s4a = a; u4b = b;
      native4u = s4a + u4b;
      wide16u = s4a + u4b;
      self16 = {12'b0, (s4a + u4b)};
      emit("su4", index, 4, 4, 1, 0, a, b, native4u, wide16u, self16);
    end
  endtask

  task automatic run_us4(input integer index, input logic [3:0] a,
                         input logic signed [3:0] b);
    begin
      u4a = a; s4b = b;
      native4u = u4a + s4b;
      wide16u = u4a + s4b;
      self16 = {12'b0, (u4a + s4b)};
      emit("us4", index, 4, 4, 0, 1, a, b, native4u, wide16u, self16);
    end
  endtask

  task automatic run_su48(input integer index, input logic signed [3:0] a,
                          input logic [7:0] b);
    begin
      s4a = a; u8b = b;
      native8u = s4a + u8b;
      wide16u = s4a + u8b;
      self16 = {8'b0, (s4a + u8b)};
      emit("su48", index, 4, 8, 1, 0, a, b, native8u, wide16u, self16);
    end
  endtask

  task automatic run_us48(input integer index, input logic [7:0] a,
                          input logic signed [3:0] b);
    begin
      u8a = a; s4b = b;
      native8u = u8a + s4b;
      wide16u = u8a + s4b;
      self16 = {8'b0, (u8a + s4b)};
      emit("us48", index, 8, 4, 0, 1, a, b, native8u, wide16u, self16);
    end
  endtask

  task automatic run_cast4(input integer index, input logic signed [3:0] a,
                           input logic [3:0] b);
    logic [15:0] ordinary;
    logic signed [15:0] signed_cast;
    logic [15:0] unsigned_cast;
    begin
      s4a = a; u4b = b;
      ordinary = s4a + u4b;
`ifdef MUTANT_DROP_CASTS
      signed_cast = s4a + u4b;
      unsigned_cast = s4a + u4b;
`else
      signed_cast = s4a + $signed(u4b);
      unsigned_cast = $unsigned(s4a) + u4b;
`endif
      $display("OBS id=cast4_%0d family=cast4 aw=4 bw=4 as=1 bs=0 a=%0h b=%0h native=%0h wide=%0h self=%0h",
               index, a, b, ordinary, signed_cast, unsigned_cast);
      observations = observations + 1;
    end
  endtask

  initial begin
    observations = 0;

    run_ss4(0, -4'sd8, -4'sd1);
    run_ss4(1, -4'sd2,  4'sd1);
    run_ss4(2,  4'sd7,  4'sd1);
    run_uu4(0, 4'd14, 4'd2);
    run_uu4(1, 4'd15, 4'd1);
    run_uu4(2, 4'd3,  4'd4);

    run_ss8(0, -8'sd128, -8'sd1);
    run_ss8(1, -8'sd2,    8'sd1);
    run_ss8(2,  8'sd127,  8'sd1);
    run_uu8(0, 8'd254, 8'd2);
    run_uu8(1, 8'd255, 8'd1);
    run_uu8(2, 8'd3,   8'd4);

    run_ss48(0, -4'sd8, -8'sd128);
    run_ss48(1, -4'sd2,  8'sd1);
    run_ss48(2,  4'sd7,  8'sd127);
    run_ss84(0, -8'sd128, -4'sd8);
    run_ss84(1, -8'sd2,    4'sd1);
    run_ss84(2,  8'sd127,  4'sd7);

    run_uu48(0, 4'd14, 8'd254);
    run_uu48(1, 4'd15, 8'd255);
    run_uu48(2, 4'd3,  8'd4);
    run_uu84(0, 8'd254, 4'd14);
    run_uu84(1, 8'd255, 4'd15);
    run_uu84(2, 8'd3,   4'd4);

    run_su4(0, -4'sd2, 4'd1);
    run_su4(1, -4'sd8, 4'd15);
    run_su4(2,  4'sd7, 4'd15);
    run_us4(0, 4'd1,  -4'sd2);
    run_us4(1, 4'd15, -4'sd8);
    run_us4(2, 4'd15,  4'sd7);

    run_su48(0, -4'sd2, 8'd1);
    run_su48(1, -4'sd8, 8'd255);
    run_su48(2,  4'sd7, 8'd254);
    run_us48(0, 8'd1,   -4'sd2);
    run_us48(1, 8'd255, -4'sd8);
    run_us48(2, 8'd254,  4'sd7);

    run_cast4(0, -4'sd2, 4'd1);
    run_cast4(1, -4'sd2, 4'd15);
    run_cast4(2,  4'sd7, 4'd15);
    run_cast4(3, -4'sd8, 4'd15);

    $display("SIM_SUMMARY observations=%0d", observations);
    $finish;
  end
endmodule
