`timescale 1ns/1ps

module procedural_condition_semantics;
  bit clock, enabled, gate, q, bypass;
  int updates;

  always @(posedge clock) begin
    if (enabled) begin
      q = q & gate;  // RHS_BEFORE_WRITE
      updates++;
    end
    if (bypass)
      q = 1;
  end

  initial begin
    bypass = 1;
    #1 clock = 1;
    #1 clock = 0;
    bypass = 0;
    if (q != 1 || updates != 0) $fatal(1, "skipped RHS changed state");
    enabled = 1;
    #1 clock = 1;
    #1;
    if (q != 0 || updates != 1) $fatal(1, "RHS did not execute exactly once");
    $display("PROCEDURAL_CONDITION_PASS");
    $finish;
  end
endmodule
