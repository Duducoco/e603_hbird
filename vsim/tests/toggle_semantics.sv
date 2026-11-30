`timescale 1ns/1ps

module toggle_semantics;
    logic initial_high;
    logic delayed_high;
    logic known_rise;
    logic pulse;
    logic [0:3] ascending;
    logic [3:0] descending;
    logic [447:0] wide_bus;
    logic _leading;
    logic gap_rise, gap_fall;

    generate
        if (1) begin : scope__05F
            logic signal__id;
            logic signal___05Fid;
            initial begin
                signal__id = 0;
                signal___05Fid = 0;
                #2 signal__id = 1;
                #2 signal__id = 0;
                $display("scoped signals=%b%b", signal__id, signal___05Fid);
            end
        end
    endgenerate

    initial begin
        initial_high = 1;
        known_rise = 0;
        pulse = 0;
        ascending = 0;
        descending = 0;
        wide_bus = 0;
        _leading = 0;
        gap_rise = 0;
        gap_fall = 1;
        #2;
        delayed_high = 1;
        known_rise = 1;
        pulse = 1;
        ascending[0] = 1;
        descending[0] = 1;
        wide_bus[447] = 1;
        _leading = 1;
        gap_rise = 1'bx;
        gap_fall = 1'bx;
        #2;
        pulse = 0;
        ascending[1] = 1;
        descending[1] = 1;
        wide_bus[447] = 0;
        _leading = 0;
        gap_rise = 1;
        gap_fall = 0;
        #2;
        ascending[1] = 0;
        descending[1] = 0;
        $display("observed=%b", {initial_high, delayed_high, known_rise, pulse, ascending,
                                 descending, wide_bus, _leading});
        $display("after unknown gap=%b%b", gap_rise, gap_fall);
        #2 $finish;
    end
endmodule
