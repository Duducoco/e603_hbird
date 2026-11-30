`timescale 1ns/1ps

module toggle_pin_receiver(input logic received);
    always @(received) $display("%m received=%b", received);
endmodule

module toggle_pin_semantics;
    logic stimulus;
    wire tie_alias = 1'b1;
    toggle_pin_receiver tied(.received(1'b1));
    toggle_pin_receiver aliased(.received(tie_alias));
    toggle_pin_receiver driven(.received(stimulus));

    initial begin
        stimulus = 0;
        #2 stimulus = 1;
        #2 $finish;
    end
endmodule
