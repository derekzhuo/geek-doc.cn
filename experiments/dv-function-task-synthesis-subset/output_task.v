module output_task (
    input  wire [1:0] a,
    input  wire [1:0] b,
    output reg  [1:0] sum
);
    task automatic add_to_output;
        input  [1:0] lhs;
        input  [1:0] rhs;
        output [1:0] value;
        begin
            value = lhs + rhs;
        end
    endtask

    always @* begin
        add_to_output(a, b, sum);
    end
endmodule
