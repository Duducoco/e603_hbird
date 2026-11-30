`timescale 1ns/1ps

module clic_irq_semantics;
    logic clk = 0;
    logic rst_n = 0;
    logic [1:0] mode = 2'b01;
    logic clear = 0;
    logic [6:0] clear_id = 0;
    logic write_pending = 0;
    wire [7:0] pending [2];

    always #5 clk = ~clk;

    for (genvar lane = 0; lane < 2; lane++) begin : irq
        l7ta1ic337vyb9nlyc5 #(lane + 3, 7) dut (
            clk, rst_n, 1'b0, mode, clear, clear_id, write_pending, 1'b1, 32'b1,
            /* interrupt request */ , pending[lane]
        );
    end

    initial begin
        #1;
        @(negedge clk);
        rst_n = 1;
        write_pending = 1;
        @(negedge clk);
        if ({pending[1], pending[0]} !== 16'h0101)
            $fatal(1, "software write did not set both pending bits");
        write_pending = 0;
        clear = 1;
        clear_id = 3;
        @(negedge clk);
        if ({pending[1], pending[0]} !== 16'h0100)
            $fatal(1, "clear for interrupt three changed the wrong pending bit");
        clear_id = 4;
        @(negedge clk);
        if ({pending[1], pending[0]} !== 16'h0000)
            $fatal(1, "clear for interrupt four did not clear its pending bit");
        // Both edge detectors stay low. Only the ternary selector changes.
        mode = 2'b11;
        @(negedge clk);
        mode = 0;
        @(negedge clk);
        $display("CLIC_IRQ_PASS");
        $finish;
    end
endmodule
