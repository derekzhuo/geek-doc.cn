// 打拍拆环版本：环上每个节点引用的都是上一拍寄存器值 g_q，
// 组合路径只从 g_q 指向 g，回环经过 always_ff 的时钟沿切断。
// 代价是请求优先级沿环每拍只传播一个节点，绕满整环需要 N 拍。
module ring_cut #(parameter int N = 16) (
    input  logic          clk,
    input  logic [N-1:0]  req,
    input  logic [N-1:0]  pri,
    output logic [N-1:0]  g
);
    logic [N-1:0] g_q;
    for (genvar i = 0; i < N; i++) begin: g_node
        localparam int PREV = (i == 0) ? N-1 : i-1;
        assign g[i] = req[i] ? pri[i] : g_q[PREV];
    end
    always_ff @(posedge clk) g_q <= g;
endmodule
