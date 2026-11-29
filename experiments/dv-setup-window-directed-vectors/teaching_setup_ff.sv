`timescale 1ps/1ps

// 教学模型：用显式窗口演示“沿前稳定”这一采样契约。
// SETUP_WINDOW 仅是本实验参数，不对应任何真实标准单元数值。
module teaching_setup_ff #(
    parameter time SETUP_WINDOW = 2000
) (
    input  logic clk,
    input  logic rst_n,
    input  logic d,
    output logic q
);
    time last_d_change;

    always @(d) begin
        last_d_change = $time;
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            q <= 1'b0;
        end else begin
`ifdef BUG_IGNORE_SETUP_WINDOW
            // 故障注入：无论 D 何时变化，都直接采样。
            q <= d;
`else
            if (($time - last_d_change) >= SETUP_WINDOW) begin
                q <= d;
            end else begin
                // 窗口内变化时，本模型拒绝承诺一个确定的采样值。
                q <= 1'bx;
            end
`endif
        end
    end
endmodule
