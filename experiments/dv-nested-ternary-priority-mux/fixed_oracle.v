`timescale 1ns/1ps

// Independent fixed oracle: a condition table chooses a symbolic operation.
// It does not instantiate or reuse any DUT expression.
module fixed_oracle(
    input c0, input c1,
    input d0, input d1, input d2,
    output reg y
);
    reg [1:0] op;
    reg lower;

    function automatic merge_bits(input a, input b);
        begin
            case ({a, b})
                2'b00: merge_bits = 1'b0;
                2'b11: merge_bits = 1'b1;
                default: merge_bits = 1'bx;
            endcase
        end
    endfunction

    always @* begin
        // op: 0=d0, 1=lower, 2=merge(d0,lower), 3=merge(d0,d1).
        case ({c0, c1})
            2'b00, 2'b01: begin op = 2'd1; end
            2'b10, 2'b11: begin op = 2'd0; end
            2'b0x, 2'b0z: begin op = 2'd1; end
            2'b1x, 2'b1z: begin op = 2'd0; end
            2'bx0, 2'bz0: begin op = 2'd2; end
            2'bx1, 2'bz1: begin op = 2'd3; end
            default:      begin op = 2'd2; end
        endcase

        case (c1)
            1'b0: lower = d2;
            1'b1: lower = d1;
            default: lower = merge_bits(d1, d2);
        endcase

        case (op)
            2'd0: y = d0;
            2'd1: y = lower;
            2'd2: y = merge_bits(d0, lower);
            default: y = merge_bits(d0, d1);
        endcase
    end
endmodule
