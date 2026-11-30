module loop_zero (
    output wire y
);
    wire a;
    wire b;
    wire c;

    // Deliberate three-inverter zero-delay loop for the timeout negative control.
    assign a = ~c;
    assign b = ~a;
    assign c = ~b;
    assign y = a;
endmodule
