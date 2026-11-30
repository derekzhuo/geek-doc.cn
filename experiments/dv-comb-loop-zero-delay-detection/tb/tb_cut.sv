`timescale 1ns/1ps
module tb_cut;
    reg seed;
    wire a;
    wire b;
    integer checks;

    loop_cut dut (.seed(seed), .a(a), .b(b));

    task check_seed(input reg value);
        begin
            seed = value;
            #1;
            if ((b !== value) || (a !== ~value)) begin
                $display("CUT_MISMATCH seed=%b a=%b b=%b", value, a, b);
                $fatal(1, "cut feedback check failed");
            end
            checks = checks + 1;
            $display("CUT_OK seed=%b a=%b b=%b", value, a, b);
        end
    endtask

    initial begin
        checks = 0;
        check_seed(1'b0);
        check_seed(1'b1);
        $display("CUT_SUMMARY checks=%0d status=PASS", checks);
        $finish;
    end
endmodule
