module cnt_bad (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       en,
    output wire [3:0] count,
    output wire       safe
);
    reg [3:0] count_r;

    initial count_r = 4'd0;

    always @(posedge clk) begin
        if (!rst_n)
            count_r <= 4'd0;
        else if (en) begin
            if (count_r == 4'd9)
                count_r <= 4'd12;
            else if (count_r == 4'd12)
                count_r <= 4'd0;
            else
                count_r <= count_r + 4'd1;
        end
    end

    assign count = count_r;
    assign safe  = (count_r < 4'd10);
endmodule
