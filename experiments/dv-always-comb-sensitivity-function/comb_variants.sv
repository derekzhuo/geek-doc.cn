`timescale 1ns/1ps
module comb_explicit (
    input  logic a,
    input  logic b,
    input  logic bias,
    output logic y
);
    function automatic logic mix(input logic lhs, input logic rhs);
        mix = lhs ^ rhs ^ bias;
    endfunction

`ifdef FIX_SENSITIVITY
    always @(a or b or bias) begin
`else
    always @(a or b) begin
`endif
        $display("ENTER time=%0t process=explicit", $time);
        y = mix(a, b);
    end
endmodule

module comb_wildcard (
    input  logic a,
    input  logic b,
    input  logic bias,
    output logic y
);
    function automatic logic mix(input logic lhs, input logic rhs);
        mix = lhs ^ rhs ^ bias;
    endfunction

`ifdef FIX_SENSITIVITY
    always_comb begin
`else
    always @* begin
`endif
        $display("ENTER time=%0t process=wildcard", $time);
        y = mix(a, b);
    end
endmodule

module comb_always (
    input  logic a,
    input  logic b,
    input  logic bias,
    output logic y
);
    function automatic logic mix(input logic lhs, input logic rhs);
        mix = lhs ^ rhs ^ bias;
    endfunction

    always_comb begin
        $display("ENTER time=%0t process=always_comb", $time);
        y = mix(a, b);
    end
endmodule
