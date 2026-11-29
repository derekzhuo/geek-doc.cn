`timescale 1ns/1ps

// Verification-oriented behavioral model.  The 11 -> 00 transition is
// deliberately marked unknown; it is not a claim about transistor behavior.
module sr_latch_behavioral (
    input  wire s,
    input  wire r,
    output reg  q,
    output reg  qn
);
    reg [1:0] last_sr;

    initial begin
        q = 1'bx;
        qn = 1'bx;
        last_sr = 2'b00;
    end

    always @(s or r) begin
        case ({s, r})
            2'b00: begin
                if (last_sr == 2'b11) begin
                    q = 1'bx;
                    qn = 1'bx;
                end
            end
            2'b01: begin
                if (last_sr == 2'b11) begin q = 1'b1; qn = 1'b0; end
                else begin q = 1'b0; qn = 1'b1; end
            end
            2'b10: begin
                if (last_sr == 2'b11) begin q = 1'b0; qn = 1'b1; end
                else begin q = 1'b1; qn = 1'b0; end
            end
            2'b11: begin q = 1'b0; qn = 1'b0; end
            default: begin q = 1'bx; qn = 1'bx; end
        endcase
        last_sr = {s, r};
    end
endmodule
