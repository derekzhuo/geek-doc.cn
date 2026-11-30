`timescale 1ns/1ps
module tb_delayed;
    reg enable;
    wire a;
    wire b;
    integer changes;
    integer checks;

    loop_delayed dut (.enable(enable), .a(a), .b(b));

    always @(a) begin
        if (enable)
            changes = changes + 1;
    end

    task expect_ab(input reg expected_a, input reg expected_b);
        begin
            if ((a !== expected_a) || (b !== expected_b)) begin
                $display("DELAYED_MISMATCH time=%0t a=%b b=%b expected=%b%b",
                         $time, a, b, expected_a, expected_b);
                $fatal(1, "delayed loop state mismatch");
            end
            checks = checks + 1;
            $display("DELAYED_OK time=%0t a=%b b=%b", $time, a, b);
        end
    endtask

    initial begin
        enable = 1;
        #1 enable = 0;
        changes = 0;
        checks = 0;
        #5;
        expect_ab(0, 0);
        enable = 1;
        #5;   // t=11
        expect_ab(1, 1);
        #4;   // t=15
        expect_ab(0, 0);
        enable = 0;
        #5;   // t=20
        expect_ab(0, 0);
        $display("DELAYED_SUMMARY checks=%0d changes_while_enabled=%0d status=PASS",
                 checks, changes);
        $finish;
    end
endmodule
