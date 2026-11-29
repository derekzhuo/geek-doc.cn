`timescale 1ns/1ps

module tb_updown_counter;
    parameter integer SATURATE = 0;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic en = 1'b0;
    logic dir_up = 1'b1;
    logic [3:0] count;

    integer vector_fd;
    integer trace_fd;
    integer scan_rc;
    integer step = 0;
    integer rst_value;
    integer en_value;
    integer dir_value;
    string vector_path;
    string trace_path;
    string tag;

    updown_counter #(.WIDTH(4), .SATURATE(SATURATE)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .en(en),
        .dir_up(dir_up),
        .count(count)
    );

    always #5 clk = ~clk;

    initial begin
        $timeformat(-9, 0, "", 10);
        if (!$value$plusargs("VECTORS=%s", vector_path)) begin
            $display("ERROR missing +VECTORS=<path>");
            $fatal(2);
        end
        if (!$value$plusargs("TRACE=%s", trace_path)) begin
            $display("ERROR missing +TRACE=<path>");
            $fatal(2);
        end

        vector_fd = $fopen(vector_path, "r");
        trace_fd = $fopen(trace_path, "w");
        if ((vector_fd == 0) || (trace_fd == 0)) begin
            $display("ERROR cannot open vectors or trace");
            $fatal(2);
        end
        $fdisplay(trace_fd, "step,time_ns,tag,rst_n,en,dir_up,count");

        while (!$feof(vector_fd)) begin
            scan_rc = $fscanf(vector_fd, "%d %d %d %s\n",
                              rst_value, en_value, dir_value, tag);
            if (scan_rc == 4) begin
                @(negedge clk);
                rst_n = rst_value[0];
                en = en_value[0];
                dir_up = dir_value[0];
                @(posedge clk);
                #1ps;
                step = step + 1;
                $fdisplay(trace_fd, "%0d,%0t,%s,%0d,%0d,%0d,%0d",
                          step, $time, tag, rst_n, en, dir_up, count);
            end else if (scan_rc != -1) begin
                $display("ERROR malformed vector near step %0d", step + 1);
                $fatal(2);
            end
        end

        $fclose(vector_fd);
        $fclose(trace_fd);
        if (SATURATE == 0)
            $display("TRACE_DONE spec=wrap steps=%0d path=%s", step, trace_path);
        else
            $display("TRACE_DONE spec=saturation steps=%0d path=%s", step, trace_path);
        $finish;
    end
endmodule
