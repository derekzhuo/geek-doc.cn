`timescale 1ns/1ps

module hierarchical_fsm (
    input  logic clk,
    input  logic rst_n,
    input  logic start,
    input  logic abort,
    input  logic child_done,
    input  logic fault_inject,
    output logic enter_active,
    output logic exit_active,
    output logic enter_prepare,
    output logic exit_prepare,
    output logic enter_run,
    output logic exit_run
);

    typedef enum logic [1:0] {IDLE, ACTIVE, FAULT} parent_t;
    typedef enum logic {PREPARE, RUN} child_t;

    parent_t parent;
    child_t child;
    logic [1:0] fault_delay;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            parent        <= IDLE;
            child         <= PREPARE;
            fault_delay   <= 2'b00;
            enter_active  <= 1'b0;
            exit_active   <= 1'b0;
            enter_prepare <= 1'b0;
            exit_prepare  <= 1'b0;
            enter_run     <= 1'b0;
            exit_run      <= 1'b0;
        end else begin
            enter_active  <= 1'b0;
            exit_active   <= 1'b0;
            enter_prepare <= 1'b0;
            exit_prepare  <= 1'b0;
            enter_run     <= 1'b0;
            exit_run      <= 1'b0;

            // Deliberate defect for the negative test: repeat parent exit
            // two cycles after an abort, leaving a one-cycle low gap.
            fault_delay <= {fault_delay[0], 1'b0};
            if (fault_delay[1])
                exit_active <= 1'b1;

            case (parent)
                IDLE: begin
                    if (start) begin
                        parent        <= ACTIVE;
                        child         <= PREPARE;
                        enter_active  <= 1'b1;
                        enter_prepare <= 1'b1;
                    end
                end

                ACTIVE: begin
                    if (abort) begin
                        parent       <= FAULT;
                        child        <= PREPARE;
                        exit_active  <= 1'b1;
                        fault_delay <= fault_inject ? 2'b01 : 2'b00;
                        if (child == PREPARE)
                            exit_prepare <= 1'b1;
                        else
                            exit_run <= 1'b1;
                    end else begin
                        case (child)
                            PREPARE: begin
                                child        <= RUN;
                                exit_prepare <= 1'b1;
                                enter_run    <= 1'b1;
                            end
                            RUN: begin
                                if (child_done) begin
                                    parent       <= IDLE;
                                    child        <= PREPARE;
                                    exit_active  <= 1'b1;
                                    exit_run     <= 1'b1;
                                end
                            end
                        endcase
                    end
                end

                FAULT: begin
                    if (start && !abort) begin
                        parent        <= ACTIVE;
                        child         <= PREPARE;
                        enter_active  <= 1'b1;
                        enter_prepare <= 1'b1;
                    end
                end

                default: begin
                    parent <= IDLE;
                    child  <= PREPARE;
                end
            endcase
        end
    end

endmodule
