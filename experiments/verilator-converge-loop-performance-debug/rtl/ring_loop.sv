// 组合逻辑环版本：N 个节点首尾相接的循环优先级 mux 环。
// 每个节点自己有请求时输出自己的优先级，否则取前一节点的输出；
// 0 号节点的“前一节点”是 N-1 号，环在没有寄存器的情况下闭合。
module ring_loop #(parameter int N = 16) (
    input  logic [N-1:0] req,
    input  logic [N-1:0] pri,
    output logic [N-1:0] g
);
    for (genvar i = 0; i < N; i++) begin: g_node
        localparam int PREV = (i == 0) ? N-1 : i-1;
        assign g[i] = req[i] ? pri[i] : g[PREV];
    end
endmodule
