`timescale 1ns/1ps

module tb_onehot_fsm;
    reg clk = 1'b0;
    reg rst = 1'b0;
    reg start = 1'b0;
    reg finish = 1'b0;
    reg ack = 1'b0;
    wire busy;
    wire done;
    integer tests = 0;
    integer passed = 0;
    integer failed = 0;

    onehot_fsm #(.STATE_W(3)) dut (
        .clk(clk), .rst(rst), .start(start), .finish(finish), .ack(ack),
        .busy(busy), .done(done)
    );

    always #5 clk = ~clk;

    task check_state(input [8*16-1:0] kind, input [2:0] expected);
        reg [1:0] expected_bd;
        begin
            tests = tests + 1;
            case (expected)
                3'b010: expected_bd = 2'b10;
                3'b100: expected_bd = 2'b01;
                default: expected_bd = 2'b00;
            endcase
            if (dut.state === expected && {busy, done} === expected_bd) begin
                passed = passed + 1;
                $display("CHECK kind=%0s expected=%03b actual=%03b bd=%02b PASS",
                         kind, expected, dut.state, {busy, done});
            end else begin
                failed = failed + 1;
                $display("DIAG kind=%0s expected=%03b actual=%03b expected_bd=%02b actual_bd=%02b",
                         kind, expected, dut.state, expected_bd, {busy, done});
            end
        end
    endtask

    task inject_and_check(input [2:0] bad_state);
        begin
            @(negedge clk);
            #1 force dut.state = bad_state;
            #1 release dut.state;
            $display("WITNESS inject=%03b release_before_next_posedge=1", bad_state);
            @(posedge clk);
            #1 check_state("illegal", 3'b001);
        end
    endtask

    initial begin
        rst = 1'b1;
        @(posedge clk);
        #1 check_state("reset", 3'b001);
        @(negedge clk);
        rst = 1'b0;
        start = 1'b1;
        @(posedge clk);
        #1 check_state("legal", 3'b010);
        $display("LEGAL transition=IDLE_TO_RUN");
        @(negedge clk);
        start = 1'b0;
        finish = 1'b1;
        @(posedge clk);
        #1 check_state("legal", 3'b100);
        $display("LEGAL transition=RUN_TO_DONE");
        @(negedge clk);
        finish = 1'b0;
        ack = 1'b1;
        @(posedge clk);
        #1 check_state("legal", 3'b001);
        $display("LEGAL transition=DONE_TO_IDLE");
        @(negedge clk);
        ack = 1'b0;

        inject_and_check(3'b000);
        inject_and_check(3'b011);
        inject_and_check(3'b101);
        inject_and_check(3'b110);
        inject_and_check(3'b111);

        $display("SUMMARY tests=%0d passed=%0d failed=%0d", tests, passed, failed);
        if (failed == 0 && tests == 9) begin
            $display("RESULT PASS");
            $finish;
        end else begin
            $display("RESULT FAIL");
            $fatal(1, "onehot recovery witness rejected the faulty default");
        end
    end
endmodule
