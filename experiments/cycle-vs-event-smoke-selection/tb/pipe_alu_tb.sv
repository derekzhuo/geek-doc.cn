`timescale 1ns/1ps

module pipe_alu_tb;
    logic clk;
    logic rst;
    logic in_valid;
    logic [1:0] op;
    logic [7:0] a, b;
    logic out_valid;
    logic [15:0] out_data;

    integer cycles;
    integer cycle;
    integer errors;
    integer valid_count;
    integer fd;
    integer fields;
    integer scan_cycle;
    reg expected_valid;
    reg [15:0] expected_data;
    reg [15:0] checksum;
    reg [31:0] lcg;
    string vector_path;
    string engine;

    pipe_alu dut (
        .clk(clk),
        .rst(rst),
        .in_valid(in_valid),
        .op(op),
        .a(a),
        .b(b),
        .out_valid(out_valid),
        .out_data(out_data)
    );

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        rst = 1'b1;
        in_valid = 1'b0;
        op = 2'd0;
        a = 8'd0;
        b = 8'd0;
        cycles = 0;
        errors = 0;
        valid_count = 0;
        checksum = 16'd0;
        lcg = 32'h193a67bd;
        scan_cycle = 0;
        engine = "unknown";

        if (!$value$plusargs("ENGINE=%s", engine)) begin
            engine = "unknown";
        end

        if ($value$plusargs("VECTORS=%s", vector_path)) begin
            fd = $fopen(vector_path, "r");
            if (fd == 0) begin
                $display("ERROR cannot open vectors: %s", vector_path);
                $fatal(1);
            end

            fields = $fscanf(fd, "%b %b %h %h %h %b %h\n",
                             rst, in_valid, op, a, b,
                             expected_valid, expected_data);
            while (fields == 7) begin
                @(posedge clk);
                #1;
                scan_cycle = scan_cycle + 1;
                checksum = checksum ^ out_data;
                if (out_valid === 1'b1) begin
                    valid_count = valid_count + 1;
                end
                if ((out_valid !== expected_valid) ||
                    (out_data !== expected_data)) begin
                    errors = errors + 1;
                    if (errors <= 5) begin
                        $display("MISMATCH cycle=%0d expected v=%b d=%04h got v=%b d=%04h",
                                 scan_cycle - 1, expected_valid, expected_data,
                                 out_valid, out_data);
                    end
                end
                fields = $fscanf(fd, "%b %b %h %h %h %b %h\n",
                                 rst, in_valid, op, a, b,
                                 expected_valid, expected_data);
            end
            $fclose(fd);
            cycles = scan_cycle;
        end else begin
            if (!$value$plusargs("CYCLES=%d", cycles)) begin
                cycles = 500000;
            end
            for (cycle = 0; cycle < cycles; cycle = cycle + 1) begin
                if (cycle < 2) begin
                    rst = 1'b1;
                    in_valid = 1'b0;
                    op = 2'd0;
                    a = 8'd0;
                    b = 8'd0;
                end else begin
                    rst = 1'b0;
                    lcg = lcg * 32'd1664525 + 32'd1013904223;
                    in_valid = lcg[24];
                    op = lcg[1:0];
                    a = lcg[15:8];
                    b = lcg[23:16];
                end
                @(posedge clk);
                #1;
                checksum = checksum ^ out_data;
                if (out_valid === 1'b1) begin
                    valid_count = valid_count + 1;
                end
            end
        end

        $display("RESULT engine=%s cycles=%0d errors=%0d checksum=%04x valid_count=%0d",
                 engine, cycles, errors, checksum, valid_count);
        if (errors != 0) begin
            $fatal(1);
        end
        $finish;
    end
endmodule
