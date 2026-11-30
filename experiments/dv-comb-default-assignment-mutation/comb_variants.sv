`timescale 1ns/1ps

module comb_default_before (
    input  logic [1:0] op,
    input  logic       a,
    input  logic       b,
    output logic       status,
    output logic       y
);
    always @* begin
        y      = a & b;
        status = 1'b0;
        case (op)
            2'b00: begin y = a & b; status = 1'b1; end
            2'b01: begin y = a | b; status = 1'b1; end
            2'b10: begin y = a ^ b; status = 1'b1; end
            2'b11: begin y = ~a;    status = 1'b0; end
        endcase
    end
endmodule

module comb_full_else (
    input  logic [1:0] op,
    input  logic       a,
    input  logic       b,
    output logic       status,
    output logic       y
);
    always @* begin
        status = (op != 2'b11);
        if (op == 2'b00)
            y = a & b;
        else if (op == 2'b01)
            y = a | b;
        else if (op == 2'b10)
            y = a ^ b;
        else
            y = ~a;
    end
endmodule

module comb_full_case (
    input  logic [1:0] op,
    input  logic       a,
    input  logic       b,
    output logic       status,
    output logic       y
);
    always @* begin
        case (op)
            2'b00: begin y = a & b; status = 1'b1; end
            2'b01: begin y = a | b; status = 1'b1; end
            2'b10: begin y = a ^ b; status = 1'b1; end
            2'b11: begin
`ifdef FIX_CASE_MISSING
                y = ~a;
`endif
                status = 1'b0;
            end
        endcase
    end
endmodule

module comb_default_overwrite (
    input  logic [1:0] op,
    input  logic       a,
    input  logic       b,
    output logic       status,
    output logic       y
);
    always @* begin
        y      = a & b;
        status = 1'b0;
        case (op)
            2'b00: begin y = a & b; status = 1'b1; end
            2'b01: begin y = a | b; status = 1'b1; end
            2'b10: begin
`ifdef FIX_DEFAULT_OVERWRITE
                y = a ^ b;
`else
                y = a | b;
`endif
                status = 1'b1;
            end
            2'b11: begin y = ~a; status = 1'b0; end
        endcase
    end
endmodule
