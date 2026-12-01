// Three-state control FSM producing one-hot phase strobes.
module mod_ctrl (
    input  logic clk,
    input  logic rst_n,
    input  logic go,
    input  logic done_phase,
    output logic phase_load,
    output logic phase_run,
    output logic phase_done
);
    typedef enum logic [1:0] { S_LOAD, S_RUN, S_DONE } state_t;
    state_t state;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S_LOAD;
        else begin
            unique case (state)
                S_LOAD: if (go) state <= S_RUN;
                S_RUN:  if (done_phase) state <= S_DONE;
                S_DONE: state <= S_LOAD;
                default: state <= S_LOAD;
            endcase
        end
    end

    assign phase_load = (state == S_LOAD);
    assign phase_run  = (state == S_RUN);
    assign phase_done = (state == S_DONE);
endmodule
