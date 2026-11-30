`timescale 1ns/1ps

module case_entry_semantics;
  bit clock;
  logic [1:0] selector;
  bit nested;
  int plain, entered, resumed, unexpected;

  always @(posedge clock) begin
    case (selector)
      2'd0: begin  // CASE_PLAIN
        if (nested)  // NESTED_GUARD
          plain++;
      end
      2'd1: begin  // CASE_WAITING
        entered++;
        #100 resumed++;  // TIMED_STATEMENT
      end
      default: unexpected++;  // CASE_DEFAULT
    endcase
  end

  initial begin
    {selector, nested} = 3'b001;
    #1 clock = 1;
    #1 clock = 0;
    selector = 1;
    #1 clock = 1;
    #1;
    if (plain != 1 || entered != 1 || resumed != 0 || unexpected != 0)
      $fatal(1, "unexpected case execution");
    $display("CASE_ENTRY_PASS");
    $finish;
  end
endmodule
