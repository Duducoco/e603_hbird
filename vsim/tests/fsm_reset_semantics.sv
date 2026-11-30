`timescale 1ns/1ps

module fsm_reset_semantics;
    bit tck = 0;
    bit tms = 0;
    bit reset_n = 1;
    bit clk_aon = 0;
    always #2 clk_aon = !clk_aon;

    e603_dbg_top dut (
        .dm_icb_cmd_valid(1'b0), .dm_icb_rsp_ready(1'b1),
        .sba_icb_cmd_ready(1'b1), .sba_icb_rsp_valid(1'b0),
        .clk_aon(clk_aon), .disable_ext_debugger(1'b0), .override_dm_sleep(1'b0),
        .hart_id(32'b0), .dbg_toggle_a(1'b0), .core0_dbg_sleep(1'b0),
        .core0_hart_unavail(1'b0), .core0_hart_under_reset(!reset_n), .core0_dbg_mode(1'b0),
        .jtag_tck(tck), .jtag_tck_ena_in(1'b1), .jtag_tms_in(tms), .jtag_tdi_in(1'b0),
        .jtag_tdo_in(1'b0), .jtag_dwbypass(1'b1), .por_reset_n(reset_n),
        .reset_bypass(1'b1), .clkgate_bypass(1'b1)
    );

    initial begin
        #1;
        $display("FSM_BEFORE_RESET,%0d", dut.fs4oqgf7em__70e_33);
        reset_n = 0;
        #5;
        if (dut.fs4oqgf7em__70e_33 !== 4'd0) $fatal(1, "first TAP reset failed");
        reset_n = 1;
        repeat (3) begin
            #5 tck = 1;
            #5 tck = 0;
            if (dut.fs4oqgf7em__70e_33 !== 4'd1) $fatal(1, "TAP failed to enter or hold idle");
        end
        reset_n = 0;
        #5;
        if (dut.fs4oqgf7em__70e_33 !== 4'd0) $fatal(1, "second TAP reset failed");
        $display("FSM_RESET_PASS");
        $finish;
    end
endmodule
