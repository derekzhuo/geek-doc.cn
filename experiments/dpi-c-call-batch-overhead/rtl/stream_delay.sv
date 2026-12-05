// 一级流水同步 stream DUT：valid/ready 接口，数据延迟一拍输出。
// 实验主角是 DPI 调用粒度，DUT 保持最小但真实，激励经它流出后再送参考模型。
module stream_delay #(
    parameter int WIDTH = 32
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic             in_valid,
    input  logic [WIDTH-1:0] in_data,
    output logic             out_valid,
    output logic [WIDTH-1:0] out_data
);
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            out_valid <= 1'b0;
            out_data  <= '0;
        end else begin
            out_valid <= in_valid;
            out_data  <= in_data;
        end
    end
endmodule
