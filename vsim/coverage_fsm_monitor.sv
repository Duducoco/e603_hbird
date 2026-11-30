// Observe the Debug TAP state registers independently of the VCS database.
/* verilator coverage_off */
module e603_fsm_monitor #(
    parameter int WIDTH = 4,
    parameter string FSM_NAME = ""
) (
    input logic [WIDTH-1:0] state,
    input logic clock,
    input logic reset_n
);
    localparam int STATES = 1 << WIDTH;
    int unsigned state_hits [STATES] = '{default: 0};
    int unsigned arc_hits [STATES][STATES] = '{default: '{default: 0}};
    logic [WIDTH-1:0] previous_state;
    bit previous_valid = 0;
    bit reset_observed = 0;

    // All five bound registers reset to zero. The reset edge can see the old
    // value before the NBA commits, so wait for the actual reset encoding.
    always @(state or negedge reset_n or posedge clock) begin
        if (!reset_observed && reset_n === 1'b0 && state === '0)
            reset_observed = 1;
        if ($isunknown(state)) begin
            previous_valid = 0;
        end else if (reset_observed) begin
            if (!previous_valid || previous_state != state) begin
                state_hits[state]++;
                if (previous_valid)
                    arc_hits[previous_state][state]++;
            end
            previous_state = state;
            previous_valid = 1;
        end
    end

    final begin
        for (int from_state = 0; from_state < STATES; from_state++) begin
            $display("E603_NATIVE_FSM,%m,%s,state,%0d,,%0d", FSM_NAME, from_state,
                     state_hits[from_state]);
            for (int to_state = 0; to_state < STATES; to_state++) begin
                if (from_state != to_state)
                    $display("E603_NATIVE_FSM,%m,%s,arc,%0d,%0d,%0d", FSM_NAME,
                             from_state, to_state, arc_hits[from_state][to_state]);
            end
        end
    end
endmodule

`define E603_MONITOR_FSM(reg_name, width) \
    bind e603_dbg_top e603_fsm_monitor #(width, `"reg_name`") e603_fsm_``reg_name \
        (.state(reg_name), .clock(ytep56_j_33), .reset_n(r46kf_33));

`E603_MONITOR_FSM(fs4oqgf7em__70e_33, 4)
`E603_MONITOR_FSM(vqet9uxaa_xp86_33, 2)
`E603_MONITOR_FSM(nw77bpnq6ugkw_33, 2)
`E603_MONITOR_FSM(gq5vjq5r33_33, 2)
`E603_MONITOR_FSM(pod50x_d4_33, 3)
`undef E603_MONITOR_FSM
