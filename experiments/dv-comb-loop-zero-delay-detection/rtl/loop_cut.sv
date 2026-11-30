module loop_cut (
    input  wire seed,
    output wire a,
    output wire b
);
    // Recovered circuit: the b=a feedback is replaced by an independent input.
    assign a = ~b;
    assign b = seed;
endmodule
