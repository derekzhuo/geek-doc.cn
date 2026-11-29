`timescale 1ns/1ps

module tb_shift_delay_line;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg en = 1'b0;
    reg bypass = 1'b0;
    reg [31:0] din = 32'd0;
    wire [31:0] dout;
    wire dout_valid;
    integer fd;
    integer rc;
    integer vector_cycle;
    integer vector_rst_n;
    integer vector_en;
    integer vector_bypass;
    integer vector_seq;
    integer vector_birth;
    reg [8*128-1:0] header;

    shift_delay_line #(.N(4)) dut (
        .clk(clk), .rst_n(rst_n), .en(en), .bypass(bypass),
        .din(din), .dout(dout), .dout_valid(dout_valid)
    );

    always #5 clk = ~clk;

    initial begin
        fd = $fopen("vectors.txt", "r");
        if (fd == 0) begin
            $display("SIM_FATAL cannot_open_vectors");
            $fatal(1);
        end
        rc = $fgets(header, fd);
        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%d %d %d %d %d %d\n",
                         vector_cycle, vector_rst_n, vector_en,
                         vector_bypass, vector_seq, vector_birth);
            if (rc != 6) begin
                $display("SIM_FATAL malformed_vector");
                $fatal(1);
            end
            @(negedge clk);
            rst_n = vector_rst_n[0];
            en = vector_en[0];
            bypass = vector_bypass[0];
            din = {vector_seq[15:0], vector_birth[15:0]};
            @(posedge clk);
            #1;
            $display("TRACE cycle=%0d rst_n=%0d en=%0d bypass=%0d in_seq=%0d in_birth=%0d out_valid=%0d out_seq=%0d out_birth=%0d",
                     vector_cycle, rst_n, en, bypass,
                     vector_seq, vector_birth, dout_valid,
                     dout[31:16], dout[15:0]);
        end
        $fclose(fd);
        $display("SIM_DONE cycles=44");
        $finish;
    end
endmodule
