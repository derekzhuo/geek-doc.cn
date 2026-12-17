// Binary-reflected Gray code to binary. WIDTH must be at least 1.
module gray2bin #(
    parameter integer WIDTH = 4
) (
    input  logic [WIDTH-1:0] gray,
    output logic [WIDTH-1:0] bin
);
    integer i;
    logic [WIDTH-1:0] bin_value;

    initial begin
        if (WIDTH < 1) begin
            $fatal(1, "gray2bin: WIDTH must be at least 1, got %0d", WIDTH);
        end
    end

    always @* begin
        bin_value[WIDTH-1] = gray[WIDTH-1];
        for (i = WIDTH-2; i >= 0; i = i - 1) begin
            bin_value[i] = bin_value[i+1] ^ gray[i];
        end
    end

    assign bin = bin_value;
endmodule
