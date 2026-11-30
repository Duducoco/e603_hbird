`timescale 1ns/1ps

module ddr_delay_semantics;
    logic clk = 0;
    always #5 clk = ~clk;

    logic rst_n = 0;
    logic valid = 0;
    logic [31:0] address = 32'h12345678;
    logic [8:0] delay_select = 0;
    wire ready, output_valid;
    wire [31:0] output_address;

    e603_ddr_icb_cmd_delay dut (
        .i_icb_cmd_valid(valid), .i_icb_cmd_ready(ready), .i_icb_cmd_read(1'b1),
        .i_icb_cmd_addr(address), .i_icb_cmd_wdata(32'b0), .i_icb_cmd_wmask(4'b0),
        .i_icb_cmd_usr(3'b0), .o_icb_cmd_valid(output_valid), .o_icb_cmd_ready(1'b1),
        .o_icb_cmd_read(), .o_icb_cmd_addr(output_address), .o_icb_cmd_wdata(),
        .o_icb_cmd_wmask(), .o_icb_cmd_usr(), .delay_select(delay_select),
        .clkgate_bypass(1'b0), .clk(clk), .rst_n(rst_n)
    );

    task automatic send();
        valid = 1;
        @(posedge clk);
        if (ready !== 1'b1) $fatal(1, "input was not ready");
        @(negedge clk);
        valid = 0;
        wait (output_valid === 1'b1);
        if (output_address !== address) $fatal(1, "incorrect delayed address");
        @(posedge clk);
        repeat (2) @(negedge clk);
    endtask

    initial begin
        repeat (2) @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        delay_select = 0;
        send();
        @(negedge clk);
        delay_select = 3;
        send();
        $display("DDR_DELAY_PASS");
        $finish;
    end

    initial begin
        #500;
        $fatal(1, "DDR delay simulation timed out");
    end
endmodule
