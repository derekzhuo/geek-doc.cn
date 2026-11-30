function [1:0] reference_sum;
    input [3:0] vector;
    begin
        case (vector)
            4'b0000: reference_sum = 2'd0;
            4'b0001: reference_sum = 2'd1;
            4'b0010: reference_sum = 2'd2;
            4'b0011: reference_sum = 2'd3;
            4'b0100: reference_sum = 2'd1;
            4'b0101: reference_sum = 2'd2;
            4'b0110: reference_sum = 2'd3;
            4'b0111: reference_sum = 2'd0;
            4'b1000: reference_sum = 2'd2;
            4'b1001: reference_sum = 2'd3;
            4'b1010: reference_sum = 2'd0;
            4'b1011: reference_sum = 2'd1;
            4'b1100: reference_sum = 2'd3;
            4'b1101: reference_sum = 2'd0;
            4'b1110: reference_sum = 2'd1;
            4'b1111: reference_sum = 2'd2;
            default: reference_sum = 2'bxx;
        endcase
    end
endfunction
