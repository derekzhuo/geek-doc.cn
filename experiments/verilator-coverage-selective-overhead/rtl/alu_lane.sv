// 32 位累加型 ALU 车道：op 选择六种运算，acc 每个时钟沿更新
module alu_lane #(parameter int W = 32) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic [2:0]       op,
    input  logic [W-1:0]     a,
    input  logic [W-1:0]     b,
    output logic [W-1:0]     acc
);
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            acc <= '0;
        end else begin
            unique case (op)
                3'd0: acc <= acc + a;
                3'd1: acc <= acc - b;
                3'd2: acc <= acc ^ (a & b);
                3'd3: acc <= acc | (a ^ b);
                3'd4: acc <= {acc[W-2:0], acc[W-1]};
                3'd5: acc <= (a > b) ? (acc + 1'b1) : (acc - 1'b1);
                default: acc <= acc;
            endcase
        end
    end
endmodule
