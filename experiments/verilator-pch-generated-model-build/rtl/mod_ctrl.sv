// Three-phase control FSM: load -> run -> done.
module mod_ctrl (
    input  logic clk,
    input  logic rst_n,
    input  logic go,
    input  logic done_phase,
    output logic phase_load,
    output logic phase_run,
    output logic phase_done
);
    typedef enum logic [1:0] { S_LOAD, S_RUN, S_DONE } phase_t;
    phase_t phase;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) phase <= S_LOAD;
        else begin
            unique case (phase)
                S_LOAD: if (go) phase <= S_RUN;
                S_RUN:  if (done_phase) phase <= S_DONE;
                S_DONE: phase <= S_DONE;
                default: phase <= S_LOAD;
            endcase
        end
    end

    assign phase_load = (phase == S_LOAD);
    assign phase_run  = (phase == S_RUN);
    assign phase_done = (phase == S_DONE);
endmodule
