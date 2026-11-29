`timescale 1ns/1ps

module tb_wrong_simultaneous_assumption;
    reg s;
    reg r;
    wire q;
    wire qn;

    sr_latch_gate u_gate (.s(s), .r(r), .q(q), .qn(qn));

    initial begin
        s = 1'b1;
        r = 1'b1;
        #5;
        $display("ASSUME simultaneous release always produces q=1 qn=0");
        s = 1'b0;
        r = 1'b0;
        #6;
        if ({q, qn} !== 2'b10) begin
            $display("OBSERVED gate=%b%b at t=%0t", q, qn, $time);
            $fatal(1, "wrong deterministic assumption rejected");
        end
        $display("RESULT unexpected: this model matched the assumption");
        $finish;
    end
endmodule
