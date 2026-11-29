`timescale 1ns/1ps

module tb_sequence_detector_1101;
    reg clk;
    reg rst_n;
    reg bit_in;
    wire detect;

    integer stimulus_fd;
    integer scan_count;
    integer step;
    integer rst_value;
    integer bit_value;
    reg [1023:0] stimulus_path;

    sequence_detector_1101 dut (
        .clk(clk),
        .rst_n(rst_n),
        .bit_in(bit_in),
        .detect(detect)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        rst_n = 1'b0;
        bit_in = 1'b0;
        step = 0;

        if (!$value$plusargs("STIM=%s", stimulus_path)) begin
            $display("TB_ERROR missing +STIM=<path>");
            $finish(2);
        end

        stimulus_fd = $fopen(stimulus_path, "r");
        if (stimulus_fd == 0) begin
            $display("TB_ERROR cannot open stimulus");
            $finish(2);
        end

        while (!$feof(stimulus_fd)) begin
            scan_count = $fscanf(stimulus_fd, "%d %d\n", rst_value, bit_value);
            if (scan_count == 2) begin
                @(negedge clk);
                rst_n = rst_value[0];
                bit_in = bit_value[0];
                @(posedge clk);
                #1;
                $display("TRACE step=%0d rst_n=%0d bit=%0d detect=%0d",
                         step, rst_n, bit_in, detect);
                step = step + 1;
            end
        end

        $fclose(stimulus_fd);
        $display("TRACE_END steps=%0d", step);
        $finish;
    end
endmodule
