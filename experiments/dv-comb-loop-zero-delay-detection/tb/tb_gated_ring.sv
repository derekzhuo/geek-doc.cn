`timescale 1ns/1ps
module tb_gated_ring;
    reg enable;
    wire n1;
    wire n2;
    wire n3;
    integer transitions;
    integer checks;

    gated_ring dut (.enable(enable), .n1(n1), .n2(n2), .n3(n3));

    always @(n1) begin
        if (enable)
            transitions = transitions + 1;
    end

    task expect_ring(input reg expected_n1, input reg expected_n2,
                     input reg expected_n3);
        begin
            if ({n1, n2, n3} !== {expected_n1, expected_n2, expected_n3}) begin
                $display("RING_MISMATCH time=%0t ring=%b%b%b expected=%b%b%b",
                         $time, n1, n2, n3,
                         expected_n1, expected_n2, expected_n3);
                $fatal(1, "gated ring state mismatch");
            end
            checks = checks + 1;
            $display("RING_OK time=%0t ring=%b%b%b", $time, n1, n2, n3);
        end
    endtask

    initial begin
        enable = 1;
        #1 enable = 0;
        transitions = 0;
        checks = 0;
        #5;
        expect_ring(1, 0, 1);
        enable = 1;
        #12;
        enable = 0;
        #5;
        expect_ring(1, 0, 1);
        #6;
        expect_ring(1, 0, 1);
        if (transitions < 2) begin
            $display("RING_MISMATCH transitions=%0d expected_at_least=2", transitions);
            $fatal(1, "ring did not oscillate while enabled");
        end
        $display("RING_SUMMARY checks=%0d enabled_transitions=%0d stable_after_disable=PASS status=PASS",
                 checks, transitions);
        $finish;
    end
endmodule
