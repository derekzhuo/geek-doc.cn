`timescale 1ns/1ps

module tb_sipo_frame_rx;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg input_valid = 1'b0;
    reg frame_start = 1'b0;
    reg data_in = 1'b0;
    wire good_valid;
    wire [7:0] good_data;
    wire fault_valid;
    wire [7:0] fault_data;

    integer fd;
    integer rc;
    integer file_cycle;
    integer next_rst_n;
    integer next_valid;
    integer next_start;
    integer next_data;
    integer cycle;
    reg [1023:0] stimulus_path;

    always #5 clk = ~clk;

    sipo_frame_rx good (
        .clk(clk), .rst_n(rst_n), .input_valid(input_valid),
        .frame_start(frame_start), .data_in(data_in),
        .frame_valid(good_valid), .frame_data(good_data)
    );

    sipo_frame_rx #(.DROP_START_ON_FIRST_ONE(1'b1)) fault (
        .clk(clk), .rst_n(rst_n), .input_valid(input_valid),
        .frame_start(frame_start), .data_in(data_in),
        .frame_valid(fault_valid), .frame_data(fault_data)
    );

    initial begin
        if (!$value$plusargs("STIM=%s", stimulus_path)) begin
            $display("ERROR missing +STIM=<vectors.txt>");
            $finish(2);
        end
        fd = $fopen(stimulus_path, "r");
        if (fd == 0) begin
            $display("ERROR cannot open stimulus");
            $finish(2);
        end

        cycle = 0;
        while (!$feof(fd)) begin
            @(negedge clk);
            rc = $fscanf(fd, "%d %d %d %d %h\n",
                         file_cycle, next_rst_n, next_valid,
                         next_start, next_data);
            if (rc == 5) begin
                rst_n = next_rst_n[0];
                input_valid = next_valid[0];
                frame_start = next_start[0];
                data_in = next_data[0];
                @(posedge clk);
                #1;
                $display("OBS,%0d,%0d,%02x,%0d,%02x", cycle,
                         good_valid, good_data, fault_valid, fault_data);
                cycle = cycle + 1;
            end
        end
        $fclose(fd);
        $display("SIM_DONE cycles=%0d", cycle);
        $finish;
    end
endmodule
