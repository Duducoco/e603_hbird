`timescale 1ns/1ps

module startup_edges;
    logic low, high, masked;
    int low_pos, low_neg, high_pos, high_neg, masked_pos;

    always @(posedge low) ++low_pos;
    always @(negedge low) ++low_neg;
    always @(posedge high) ++high_pos;
    always @(negedge high) ++high_neg;
    always @(posedge high iff masked) ++masked_pos;

    initial begin
        low = 0;
        high = 1;
        masked = 0;
        #1;
        $display("STARTUP %0d %0d %0d %0d %0d", low_pos, low_neg, high_pos, high_neg, masked_pos);
        // Runtime writes keep both sensitivity signals from being constant-folded.
        low = 1;
        high = 0;
        #1;
        $display("TOTAL %0d %0d %0d %0d %0d", low_pos, low_neg, high_pos, high_neg, masked_pos);
        $finish;
    end
endmodule
