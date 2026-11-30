`timescale 1ns/1ps

module tb_piso_load_shift;
  logic clk = 1'b0;
  logic rst_n = 1'b0;
  logic load = 1'b0;
  logic shift = 1'b0;
  logic [7:0] parallel_in = 8'h00;
  logic good_serial, good_valid;
  logic fault_serial, fault_valid;

  integer fd;
  integer cycle;
  integer rc;
  reg [1023:0] stim_path;
  reg [8*32-1:0] label;

  piso_load_shift #(.FAULT_EMPTY_START(0)) dut_good (
    .clk(clk), .rst_n(rst_n), .load(load), .shift(shift),
    .parallel_in(parallel_in), .serial_out(good_serial), .valid(good_valid)
  );

  piso_load_shift #(.FAULT_EMPTY_START(1)) dut_fault (
    .clk(clk), .rst_n(rst_n), .load(load), .shift(shift),
    .parallel_in(parallel_in), .serial_out(fault_serial), .valid(fault_valid)
  );

  always #5 clk = ~clk;

  initial begin
    if (!$value$plusargs("STIM=%s", stim_path)) begin
      $display("ERROR missing +STIM=<vectors.txt>");
      $finish(2);
    end
    fd = $fopen(stim_path, "r");
    if (fd == 0) begin
      $display("ERROR cannot open vectors");
      $finish(2);
    end
    $display("SIM_BEGIN format=TRACE,cycle,label,rst_n,load,shift,parallel_in,good_serial,good_valid,fault_serial,fault_valid");
    cycle = 0;
    while (!$feof(fd)) begin
      rc = $fscanf(fd, "%d %s %d %d %d %h\n", cycle, label, rst_n, load, shift, parallel_in);
      if (rc == 6) begin
        @(negedge clk);
        #1;
        $display("TRACE,%0d,%0s,%0d,%0d,%0d,%02h,%0d,%0d,%0d,%0d",
          cycle, label, rst_n, load, shift, parallel_in,
          good_serial, good_valid, fault_serial, fault_valid);
      end
    end
    $fclose(fd);
    $display("SIM_END cycles=%0d", cycle);
    $finish;
  end
endmodule
