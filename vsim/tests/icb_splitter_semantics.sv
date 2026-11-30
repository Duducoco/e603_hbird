`timescale 1ns/1ps

module icb_splitter_semantics;
    logic clk = 0;
    logic rst_n = 0;
    logic cmd_valid = 0;
    logic [2:0] select_port = 3'b001;
    logic [2:0] rsp_valid = 0;
    wire cmd_ready;
    wire [2:0] out_cmd_valid, out_rsp_ready;

    always #5 clk = ~clk;

    e603_subsys_gnrl_ficb_splt #(
        .SPLT_NUM(3), .SPLT_PTR_W(3), .SPLT_PTR_1HOT(1), .FIFO_OUTS_NUM(2),
        .ALLOW_DIFF(0), .ALLOW_0CYCL_RSP(0), .USE_ALL_READY(1)
    ) dut (
        .clk(clk), .rst_n(rst_n), .clk_en(1'b1), .i_icb_splt_indic(select_port),
        .i_icb_cmd_sel(cmd_valid), .i_icb_cmd_valid(cmd_valid), .i_icb_cmd_ready(cmd_ready),
        .i_icb_cmd_read(1'b1), .i_icb_cmd_addr('0), .i_icb_cmd_wdata('0),
        .i_icb_cmd_wmask('0), .i_icb_cmd_beat('0), .i_icb_cmd_lock(1'b0),
        .i_icb_cmd_excl(1'b0), .i_icb_cmd_size('0), .i_icb_cmd_usr('0),
        .i_icb_cmd_xlen('0), .i_icb_cmd_xburst('0), .i_icb_cmd_modes('0),
        .i_icb_cmd_dmode(1'b0), .i_icb_cmd_attri('0), .i_icb_rsp_ready(1'b1),
        .o_bus_icb_cmd_ready(3'b111), .o_bus_icb_cmd_valid(out_cmd_valid),
        .o_bus_icb_rsp_valid(rsp_valid), .o_bus_icb_rsp_ready(out_rsp_ready),
        .o_bus_icb_rsp_err('0), .o_bus_icb_rsp_excl_ok('0),
        .o_bus_icb_rsp_rdata('0), .o_bus_icb_rsp_usr('0)
    );

    initial begin
        #1; // Wait past the optional initial X-to-zero clock edge.
        @(negedge clk);
        rst_n = 1;
        cmd_valid = 1;
        #1;
        if (cmd_ready !== 1'b1 || out_cmd_valid !== 3'b001)
            $fatal(1, "port zero command did not reach the bus");

        // The queued port-zero request blocks a port-one request until its response.
        @(negedge clk);
        select_port = 3'b010;
        #1;
        if (cmd_ready !== 1'b0 || out_cmd_valid !== 3'b000)
            $fatal(1, "pending port zero request did not block port one");
        rsp_valid = 3'b001;
        #1;
        if (out_rsp_ready !== 3'b001)
            $fatal(1, "port zero response was not accepted");

        @(negedge clk);
        rsp_valid = '0;
        #1;
        if (cmd_ready !== 1'b1 || out_cmd_valid !== 3'b010)
            $fatal(1, "port one command stayed blocked after port zero response");

        @(negedge clk);
        cmd_valid = 0;
        select_port = 3'b001;
        rsp_valid = 3'b010;
        #1;
        if (out_rsp_ready !== 3'b010)
            $fatal(1, "port one response was not accepted");
        @(negedge clk);
        $display("ICB_SPLITTER_PASS");
        $finish;
    end
endmodule
