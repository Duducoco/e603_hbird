`timescale 1ns/1ps

module timed_guard_semantics;
    int timeout;
    initial begin
        if ($value$plusargs("timeout=%d", timeout)) begin
            if (timeout != 0) begin
                $display("timer started");
                #timeout;
                $fatal(1, "timer expired");
            end
        end
    end
    initial #5 $finish;

    bare_delay_clocks u_clocks();
endmodule

module bare_delay_clocks;
    bit fast, slow;
    always begin
        #1 fast = ~fast;
    end
    always begin
        #50 slow = ~slow;
    end
endmodule
