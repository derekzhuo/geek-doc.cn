`timescale 1ns/1ps

module pipe3 (
    input  logic       clk,
    input  logic       rst_n,
    input  logic [7:0] din,
    output logic [7:0] s1,
    output logic [7:0] s2,
    output logic [7:0] s3
);
    logic [7:0] rhs_din;
    logic [7:0] rhs_s1;
    logic [7:0] rhs_s2;
    integer cycle;

    initial cycle = 0;

    always @(posedge clk) begin
        if (!rst_n) begin
            s1 <= 8'h00;
            s2 <= 8'h00;
            s3 <= 8'h00;
            cycle = 0;
        end else begin
            cycle = cycle + 1;

            // These debug copies make the active-region RHS values explicit.
            rhs_din = din;
            rhs_s1  = s1;
            rhs_s2  = s2;

            $display("ACTIVE cycle=%0d time=%0d rhs_din=%02x rhs_s1=%02x rhs_s2=%02x old_s1=%02x old_s2=%02x old_s3=%02x",
                     cycle, $time, din, s1, s2, s1, s2, s3);

            s1 <= din;
            s2 <= s1;
            s3 <= s2;

            $strobe("NBA cycle=%0d time=%0d new_s1=%02x new_s2=%02x new_s3=%02x",
                    cycle, $time, s1, s2, s3);
        end
    end
endmodule
