// 带子模块层级的报文处理核：顶层 fault_alu 放 FSM、接口与取数寄存器，
// 数据通路放进子模块 alu_pipe，使波形层次裁剪旋钮存在真实作用边界。
module alu_pipe #(
    parameter int INJECT_FAULT = 0
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        kick,
    input  logic [15:0] din,
    input  logic [15:0] cycle_cnt,
    output logic [15:0] result,
    output logic [31:0] acc_dbg
);
`ifdef TSTATE_RESTRICT
    // 关键状态裁剪：瞬态流水寄存器不进波形，累加器 acc 仍保留可观测性。
    // 注意 tracing_off 必须位于待隐藏信号的声明之前。
    /* verilator tracing_off */
`endif
    logic [15:0] s1_fetch, s2_exec, carry_chain;
    logic        fault_fire;
`ifdef TSTATE_RESTRICT
    /* verilator tracing_on */
`endif
    logic [31:0] acc;

    assign fault_fire = (INJECT_FAULT != 0) && (cycle_cnt >= 16'd256) && (cycle_cnt <= 16'd260);
    assign result = acc[15:0];
    assign acc_dbg = acc;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s1_fetch    <= '0;
            s2_exec     <= '0;
            carry_chain <= '0;
        end else if (kick) begin
            s1_fetch    <= din;
            s2_exec     <= din + 16'h0101;
            if (fault_fire)
                carry_chain <= 16'h0000;   // 预设故障：进位链被钉零
            else
                carry_chain <= din ^ 16'hA5A5;
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) acc <= '0;
        else if (kick)
            acc <= acc + {16'd0, s2_exec} + {16'd0, carry_chain};
    end
endmodule

module fault_alu #(
    parameter int INJECT_FAULT = 0
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        valid_in,
    input  logic [15:0] data_in,
    output logic        valid_out,
    output logic [15:0] data_out
);
    typedef enum logic [1:0] { S_FETCH = 2'd0, S_EXEC = 2'd1, S_RESP = 2'd2 } fsm_t;
    fsm_t        fsm_state;
    logic [15:0] cycle_cnt;
    logic [15:0] fetched_data;
    logic        pipe_kick;
    logic [15:0] pipe_result;
    logic [31:0] acc_dbg;

    alu_pipe #(.INJECT_FAULT(INJECT_FAULT)) u_pipe (
        .clk(clk), .rst_n(rst_n), .kick(pipe_kick),
        .din(fetched_data), .cycle_cnt(cycle_cnt),
        .result(pipe_result), .acc_dbg(acc_dbg)
    );

    assign pipe_kick = (fsm_state == S_EXEC);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fsm_state    <= S_FETCH;
            cycle_cnt    <= '0;
            fetched_data <= '0;
            valid_out    <= 1'b0;
            data_out     <= '0;
        end else begin
            cycle_cnt <= cycle_cnt + 16'd1;
            valid_out <= 1'b0;
            unique case (fsm_state)
                S_FETCH: if (valid_in) begin
                    fetched_data <= data_in;
                    fsm_state <= S_EXEC;
                end
                S_EXEC:  fsm_state <= S_RESP;
                S_RESP: begin
                    data_out  <= pipe_result;
                    valid_out <= 1'b1;
                    fsm_state <= S_FETCH;
                end
                default: fsm_state <= S_FETCH;
            endcase
        end
    end
endmodule
