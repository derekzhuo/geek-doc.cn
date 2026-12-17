// Binary to binary-reflected Gray code. WIDTH must be at least 1.
module bin2gray #(
    parameter integer WIDTH = 4
) (
    input  logic [WIDTH-1:0] bin,
    output logic [WIDTH-1:0] gray
);
    initial begin
        if (WIDTH < 1) begin
            $fatal(1, "bin2gray: WIDTH must be at least 1, got %0d", WIDTH);
        end
    end

    assign gray = bin ^ (bin >> 1);
endmodule
