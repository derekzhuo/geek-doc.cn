`timescale 1ns/1ps

// The two decoded conditions cannot both be true.
module mutex_if (
    input  wire [1:0] mode,
    input  wire       data0,
    input  wire       data1,
    output reg        y
);
    always @* begin
        y = 1'b0;
        if (mode == 2'b01)
            y = data0;
        else if (mode == 2'b10)
            y = data1;
    end
endmodule

module mutex_case_parallel (
    input  wire [1:0] mode,
    input  wire       data0,
    input  wire       data1,
    output reg        y
);
    always @* begin
        y = 1'b0;
        (* parallel_case *)
        case (1'b1)
            (mode == 2'b01): y = data0;
            (mode == 2'b10): y = data1;
            default:         y = 1'b0;
        endcase
    end
endmodule

// These requests may be high together; req_hi has priority.
module overlap_if (
    input  wire req_hi,
    input  wire req_lo,
    input  wire data_hi,
    input  wire data_lo,
    output reg  y
);
    always @* begin
        y = 1'b0;
        if (req_hi)
            y = data_hi;
        else if (req_lo)
            y = data_lo;
    end
endmodule

// Ordinary case items are tested in source order, like the if chain.
module overlap_case_ordered (
    input  wire req_hi,
    input  wire req_lo,
    input  wire data_hi,
    input  wire data_lo,
    output reg  y
);
    always @* begin
        y = 1'b0;
        case (1'b1)
            req_hi:  y = data_hi;
            req_lo:  y = data_lo;
            default: y = 1'b0;
        endcase
    end
endmodule

// Fault: this assertion is false when both requests are high.
module overlap_case_parallel (
    input  wire req_hi,
    input  wire req_lo,
    input  wire data_hi,
    input  wire data_lo,
    output reg  y
);
    always @* begin
        y = 1'b0;
        (* parallel_case *)
        case (1'b1)
            req_hi:  y = data_hi;
            req_lo:  y = data_lo;
            default: y = 1'b0;
        endcase
    end
endmodule
