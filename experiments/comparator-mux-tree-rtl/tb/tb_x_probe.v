// X 传播观察：仅用于说明仿真语义，不作为综合功能断言
`timescale 1ns/1ps
module tb_x_probe;
    reg [7:0] a, b, d0, d1, d2, d3;
    reg [3:0] req;
    reg [1:0] sel;
    wire [7:0] grant_pri, data_bal;

    comparator_mux_tree #(.WIDTH(8)) dut (
        .a(a), .b(b), .req(req), .sel(sel),
        .d0(d0), .d1(d1), .d2(d2), .d3(d3),
        .grant_pri(grant_pri), .data_bal(data_bal)
    );

    initial begin
        a = 8'h00; b = 8'h00;
        d0 = 8'h11; d1 = 8'h22; d2 = 8'h33; d3 = 8'h44;
        req = 4'bxx01; sel = 2'bx0;
        #1;
        $display("req=%b sel=%b grant_pri=%b data_bal=%b", req, sel, grant_pri, data_bal);
        $display("NOTE: X 传播只是 RTL 仿真语义，综合后硅片不会出现 X；本项不作功能断言。");
        $finish;
    end
endmodule
