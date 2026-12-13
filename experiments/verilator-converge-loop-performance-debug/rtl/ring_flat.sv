// 无环重写版本：同一个循环优先级函数，用过程式 for 循环向回扫描
// 最近的请求者。N 必须是 2 的幂，回绕用掩码完成。
// 数学不动点与 ring_loop 完全相同，但拓扑无环，Verilator 可以一次求值完。
module ring_flat #(parameter int N = 16) (
    input  logic [N-1:0] req,
    input  logic [N-1:0] pri,
    output logic [N-1:0] g
);
    localparam int MASK = N - 1;
    always_comb begin
        for (int i = 0; i < N; i++) begin
            g[i] = 1'b0;
            for (int k = 0; k < N; k++) begin
                if (req[(i - k) & MASK]) begin
                    g[i] = pri[(i - k) & MASK];
                    break;
                end
            end
        end
    end
endmodule
