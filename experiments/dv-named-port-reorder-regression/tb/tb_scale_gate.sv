`timescale 1ns/1ps

module tb_scale_gate;
    reg         enable;
    reg         valid;
    reg  [7:0]  data;
    wire        result_valid;
    wire [15:0] result;

    reg [8*80-1:0] run_id;
    reg [8*80-1:0] case_id;

`ifdef CONNECTION_NAMED
  `ifdef OMIT_VALID
    scale_gate dut (
        .enable(enable),
        .data(data),
        .result_valid(result_valid),
        .result(result)
    );
  `elsif ADD_READY_EXPLICIT
    scale_gate dut (
        .enable(enable),
        .valid(valid),
        .data(data),
        .result_valid(result_valid),
        .result(result),
        .ready(1'b1)
    );
  `else
    scale_gate dut (
        .enable(enable),
        .valid(valid),
        .data(data),
        .result_valid(result_valid),
        .result(result)
    );
  `endif
`else
  `ifdef OMIT_VALID
    scale_gate dut (enable, , data, result_valid, result);
  `elsif ADD_READY_EXPLICIT
    scale_gate dut (enable, valid, data, result_valid, result, 1'b1);
  `else
    scale_gate dut (enable, valid, data, result_valid, result);
  `endif
`endif

    task observe;
        input integer index;
        input         next_enable;
        input         next_valid;
        input [7:0]   next_data;
        begin
            enable = next_enable;
            valid = next_valid;
            data = next_data;
            #1;
            $display("OBS index=%0d enable=%0d valid=%0d data=%0d result_valid=%b result=%h",
                     index, enable, valid, data, result_valid, result);
        end
    endtask

    initial begin
        if (!$value$plusargs("RUN_ID=%s", run_id)) begin
            $display("ERROR missing RUN_ID");
            $fatal(1);
        end
        if (!$value$plusargs("CASE_ID=%s", case_id)) begin
            $display("ERROR missing CASE_ID");
            $fatal(1);
        end
        $display("RUN case=%0s run_id=%0s", case_id, run_id);
        observe(0, 1'b0, 1'b0, 8'd0);
        observe(1, 1'b1, 1'b0, 8'd5);
        observe(2, 1'b0, 1'b1, 8'd7);
        observe(3, 1'b1, 1'b1, 8'd7);
        observe(4, 1'b1, 1'b1, 8'd255);
        observe(5, 1'b0, 1'b1, 8'd9);
        observe(6, 1'b1, 1'b0, 8'd11);
        observe(7, 1'b1, 1'b1, 8'd3);
        $finish;
    end
endmodule
