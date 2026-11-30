`timescale 1ns/1ps

module case_selectors (
    input  wire       sel,
    output reg  [3:0] exact_selector,
    output reg  [3:0] casez_selector,
    output reg  [3:0] casex_selector,
    output reg  [3:0] casez_item,
    output reg  [3:0] casex_item
);
    // 分支编号就是期望值：0、1、X、Z 四个分支依次为 0、1、2、3。
    always_comb begin
        case (sel)
            1'b0:    exact_selector = 4'd0;
            1'b1:    exact_selector = 4'd1;
            1'bx:    exact_selector = 4'd2;
            1'bz:    exact_selector = 4'd3;
            default: exact_selector = 4'd15;
        endcase

        casez (sel)
            1'b0:    casez_selector = 4'd0;
            1'b1:    casez_selector = 4'd1;
            1'bx:    casez_selector = 4'd2;
            1'bz:    casez_selector = 4'd3;
            default: casez_selector = 4'd15;
        endcase

        casex (sel)
            1'b0:    casex_selector = 4'd0;
            1'b1:    casex_selector = 4'd1;
            1'bx:    casex_selector = 4'd2;
            1'bz:    casex_selector = 4'd3;
            default: casex_selector = 4'd15;
        endcase

        // 把 Z 项放到最前，单独观察“分支项中的通配”。
        casez (sel)
            1'bz:    casez_item = 4'd3;
            1'b0:    casez_item = 4'd0;
            1'b1:    casez_item = 4'd1;
            1'bx:    casez_item = 4'd2;
            default: casez_item = 4'd15;
        endcase

        casex (sel)
            1'bz:    casex_item = 4'd3;
            1'b0:    casex_item = 4'd0;
            1'b1:    casex_item = 4'd1;
            1'bx:    casex_item = 4'd2;
            default: casex_item = 4'd15;
        endcase
    end
endmodule
