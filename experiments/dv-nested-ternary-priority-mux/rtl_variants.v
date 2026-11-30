`timescale 1ns/1ps

module nested_ternary(
    input c0, input c1,
    input d0, input d1, input d2,
    output y
);
    assign y = c0 ? d0 : c1 ? d1 : d2;
endmodule

module nested_if(
    input c0, input c1,
    input d0, input d1, input d2,
    output reg y
);
    always @* begin
        if (c0)
            y = d0;
        else if (c1)
            y = d1;
        else
            y = d2;
    end
endmodule

module nested_case(
    input c0, input c1,
    input d0, input d1, input d2,
    output reg y
);
    always @* begin
        case (1'b1)
            c0:      y = d0;
            c1:      y = d1;
            default: y = d2;
        endcase
    end
endmodule

module nested_fault(
    input c0, input c1,
    input d0, input d1, input d2,
    output y
);
    // Deliberate fault: the two request levels are exchanged.
    assign y = c1 ? d1 : c0 ? d0 : d2;
endmodule

module nested_recovered(
    input c0, input c1,
    input d0, input d1, input d2,
    output y
);
    assign y = c0 ? d0 : c1 ? d1 : d2;
endmodule
