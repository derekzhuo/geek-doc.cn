`timescale 1ns/1ps

module tb_shift8;
    reg [7:0] din;
    reg [5:0] shamt;
    reg [1:0] op;
    wire [7:0] dout;

    integer fd;
    integer rc;
    integer op_i;
    integer count_i;
    reg [1023:0] vector_path;

    shift8 dut (
        .din(din),
        .shamt(shamt),
        .op(op),
        .dout(dout)
    );

    initial begin
        if (!$value$plusargs("VECTORS=%s", vector_path)) begin
            vector_path = "vectors.txt";
        end
        fd = $fopen(vector_path, "r");
        if (fd == 0) begin
            $display("FAIL cannot open vectors");
            $fatal(1);
        end

        while (!$feof(fd)) begin
            rc = $fscanf(fd, "%d %h %d\n", op_i, din, count_i);
            if (rc == 3) begin
                op = op_i[1:0];
                shamt = count_i[5:0];
                #1;
                $display("CASE %0d %02x %0d %02x", op_i, din, count_i, dout);
            end
        end
        $fclose(fd);
        $finish;
    end
endmodule
