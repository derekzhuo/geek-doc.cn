`timescale 1ns/1ps

module tb_ring_pair;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg wr_en = 1'b0;
    reg rd_en = 1'b0;
    wire [3:0] wr_ptr;
    wire [4:0] wr_seq;
    wire [3:0] rd_ptr;
    wire [4:0] rd_seq;

    integer fd;
    integer rc;
    integer cycle;
    integer v_rst_n;
    integer v_wr_en;
    integer v_rd_en;
    integer exp_wr_ptr;
    integer exp_wr_seq;
    integer exp_rd_ptr;
    integer exp_rd_seq;
    integer prev_exp_wr_ptr = 0;
    integer prev_exp_rd_ptr = 0;
    integer prev_exp_wr_seq = 0;
    integer prev_exp_rd_seq = 0;
    integer checks = 0;
    integer errors = 0;
    integer first_cycle = -1;
    integer write_wraps = 0;
    integer read_wraps = 0;
    integer write_seq_wraps = 0;
    integer read_seq_wraps = 0;

    ring_pair #(.DEPTH(10), .PTR_W(4), .SEQ_W(5)) dut (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .rd_en(rd_en),
        .wr_ptr(wr_ptr), .wr_seq(wr_seq),
        .rd_ptr(rd_ptr), .rd_seq(rd_seq)
    );

    always #5 clk = ~clk;

    initial begin
        fd = $fopen("build/vectors.txt", "r");
        if (fd == 0)
            $fatal(2, "cannot open build/vectors.txt");

        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%d %d %d %d %d %d %d %d\n",
                         cycle, v_rst_n, v_wr_en, v_rd_en,
                         exp_wr_ptr, exp_wr_seq, exp_rd_ptr, exp_rd_seq);
            if (rc == 8) begin
                @(negedge clk);
                rst_n = v_rst_n[0];
                wr_en = v_wr_en[0];
                rd_en = v_rd_en[0];
                @(posedge clk);
                #1;
                checks = checks + 1;
                if ({wr_ptr, wr_seq, rd_ptr, rd_seq} !==
                    {exp_wr_ptr[3:0], exp_wr_seq[4:0],
                     exp_rd_ptr[3:0], exp_rd_seq[4:0]}) begin
                    errors = errors + 1;
                    if (first_cycle < 0) begin
                        first_cycle = cycle;
                        $display("DIAG pointer_range cycle=%0d expected_wr_ptr=%0d actual_wr_ptr=%0d expected_wr_seq=%0d actual_wr_seq=%0d",
                                 cycle, exp_wr_ptr, wr_ptr, exp_wr_seq, wr_seq);
                    end
                end
                $display("TRACE cycle=%0d rst_n=%0d wr_en=%0d rd_en=%0d wr_ptr=%0d wr_seq=%0d rd_ptr=%0d rd_seq=%0d diff=%0d",
                         cycle, v_rst_n, v_wr_en, v_rd_en,
                         wr_ptr, wr_seq, rd_ptr, rd_seq, (wr_seq-rd_seq) & 31);

                if (v_rst_n && v_wr_en && prev_exp_wr_ptr == 9 && exp_wr_ptr == 0)
                    write_wraps = write_wraps + 1;
                if (v_rst_n && v_rd_en && prev_exp_rd_ptr == 9 && exp_rd_ptr == 0)
                    read_wraps = read_wraps + 1;
                if (v_rst_n && v_wr_en && prev_exp_wr_seq == 31 && exp_wr_seq == 0)
                    write_seq_wraps = write_seq_wraps + 1;
                if (v_rst_n && v_rd_en && prev_exp_rd_seq == 31 && exp_rd_seq == 0)
                    read_seq_wraps = read_seq_wraps + 1;
                prev_exp_wr_ptr = exp_wr_ptr;
                prev_exp_rd_ptr = exp_rd_ptr;
                prev_exp_wr_seq = exp_wr_seq;
                prev_exp_rd_seq = exp_rd_seq;
            end
        end
        $fclose(fd);
        if (errors != 0) begin
            $display("TEST_FAIL checks=%0d errors=%0d first_cycle=%0d", checks, errors, first_cycle);
            $fatal(1, "ring invariant mismatch");
        end
        $display("TEST_PASS checks=%0d errors=%0d write_wraps=%0d read_wraps=%0d write_seq_wraps=%0d read_seq_wraps=%0d",
                 checks, errors, write_wraps, read_wraps,
                 write_seq_wraps, read_seq_wraps);
        $finish;
    end
endmodule
