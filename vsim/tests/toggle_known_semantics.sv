`timescale 1ns/1ps

module toggle_known_flop(input logic clock, reset_n, enable, data_in, output wire data_out);
    logic stored;
    always @(posedge clock or negedge reset_n) begin
        if (!reset_n) stored <= 1'b1;
        else if (enable) stored <= data_in;
    end
    assign data_out = stored;
endmodule

module toggle_known_param_flop #(parameter logic [1:0] RESET_VALUE = 2'b00)
    (input logic clock, reset_n, enable, input logic [1:0] data_in, output wire [1:0] data_out);
    logic [1:0] stored;
    always @(posedge clock or negedge reset_n) begin
        if (!reset_n) stored <= RESET_VALUE;
        else if (enable) stored <= data_in;
    end
    assign data_out = stored;
endmodule

module toggle_known_pin(input wire [1:0] data_in, output wire [1:0] data_out);
    assign data_out = data_in;
endmodule

module toggle_known_pack(input wire [1:0] source, output wire [5:0] result);
    wire [2:0] banks [4:3];
    for (genvar bank = 3; bank <= 4; bank++) begin : bank_drivers
        assign banks[bank][0] = 1'b1;
        toggle_known_pin pack_pin(bank == 3 ? source : {source[0], source[1]}, banks[bank][2:1]);
    end
    assign result = {banks[4], banks[3]};
endmodule

module toggle_known_semantics;
    logic initial_high, delayed_high, known_rise, gap_fall;
    logic declaration_initialized = 1'b0;
    logic [1:0] initialized_counter = 2'b00;
    bit clock;
    logic reset_n, reset_high;
    logic [3:0] sample;
    wire reset_alias = reset_high;
    wire [3:0] sample_alias = sample;
    wire [2:0] sample_reordered = {sample[0], sample[3:2]};
    wire either = gap_fall | reset_high;
    wire both = gap_fall & initial_high;
    wire held_out, active_out;
    toggle_known_flop held(clock, reset_n, 1'b0, known_rise, held_out);
    toggle_known_flop active(clock, reset_n, 1'b1, gap_fall, active_out);
    wire [1:0] param_out;
    toggle_known_param_flop #(2'b10) param_reset(clock, reset_n, 1'b1, sample[3:2], param_out);
    logic select;
    logic [1:0] left_arm, right_arm, arithmetic_in;
    wire [1:0] selected_bits = select ? left_arm : right_arm;
    wire [1:0] sum = arithmetic_in + 2'd1;
    wire [1:0] difference = arithmetic_in - 2'd1;
    wire [1:0] parity = left_arm ^ right_arm;
    wire [1:0] pin_data;
    toggle_known_pin expression_pin((select ? left_arm : right_arm), pin_data);
    logic [2:0] dynamic_value;
    logic [1:0] compare_value, compare_rhs;
    wire unequal = compare_value != 2'b00;
    wire equal_dynamic = compare_value == compare_rhs;
    wire unequal_dynamic = compare_value != compare_rhs;
    wire any_bit = |compare_value;
    wire all_bits = &compare_value;
    wire odd_bits = ^compare_value;
    logic [3:0] shift_data;
    logic [2:0] shift_amount;
    wire [3:0] shift_left = shift_data << shift_amount;
    wire [3:0] shift_right = shift_data >> shift_amount;
    initial begin
        shift_data = 4'b1x01;
        #1 shift_amount = 3;
        #1 shift_amount = 0;
        #1 shift_amount = 1;
        #1 shift_amount = 4;
    end
    wire [6:0] padded = ~{dynamic_value * 3'd3, 4'b0};
    wire [6:0] padded_alias = padded;
    logic [4095:0] wide_source;
    wire wide_selected = wide_source[0];
    wire wide_later_rise = wide_source[1];
    wire [3:0] split_flags;
    assign split_flags[1:0] = {known_rise, delayed_high};
    assign split_flags[3:2] = {sample[0], gap_fall};
    wire [5:0] banks_flat;
    wire [1:0] bank_sink_out;
    toggle_known_pack bank_source(sample[3:2], banks_flat);
    toggle_known_pin bank_sink(banks_flat[1:0], bank_sink_out);

    always @(posedge clock or negedge reset_n)
        if (!reset_n) reset_high <= 1'b1;
        else reset_high <= 1'b0;
    always @(posedge clock) initialized_counter <= initialized_counter + 1'b1;

    initial begin
        initial_high = 1;
        known_rise = 0;
        gap_fall = 1;
        sample = 4'bx0x1;
        select = 1'bx;
        left_arm = 2'b10;
        right_arm = 2'b11;
        arithmetic_in = 2'b1x;
        dynamic_value = 3'd5;
        #1 reset_n = 0;
        #1 clock = 1;
        #1 clock = 0;
        reset_n = 1;
        delayed_high = 1;
        known_rise = 1;
        declaration_initialized = 1;
        gap_fall = 1'bx;
        sample = 4'b11zz;
        select = 0;
        arithmetic_in = 2'b01;
        dynamic_value = 3'd0;
        compare_value = 2'b1x;
        compare_rhs = 2'b00;
        wide_source = 4096'd1;
        #1 clock = 1;
        gap_fall = 0;
        sample = 4'b0100;
        select = 1;
        left_arm = 2'b00;
        arithmetic_in = 2'b00;
        dynamic_value = 3'd5;
        wide_source = 4096'd3;
        compare_value = 2'b10;
        #1;
        compare_value = 2'b11;
        compare_rhs = 2'b01;
        #1;
        compare_value = 2'b00;
        compare_rhs = 2'b00;
        #1;
        $display("observed=%b%b%b%b%b%b", initial_high, delayed_high, known_rise, gap_fall,
                 reset_high, sample);
        $display("aliases=%b:%b", reset_alias, sample_alias);
        $display("selected=%b", sample_reordered);
        $display("bitwise=%b:%b", either, both);
        $display("flop outputs=%b:%b", held_out, active_out);
        $display("parameterized flop output=%b", param_out);
        $display("derived=%b:%b:%b:%b:%b", selected_bits, pin_data, sum, difference, parity);
        $display("declaration initialization=%b", declaration_initialized);
        $display("initialized counter=%b", initialized_counter);
        $display("padded=%b:%b", padded, padded_alias);
        $display("wide source bits=%b%b", wide_later_rise, wide_selected);
        $display("split flags=%b", split_flags);
        $display("compare/reductions=%b%b%b%b", unequal, any_bit, all_bits, odd_bits);
        $display("dynamic comparisons=%b%b", equal_dynamic, unequal_dynamic);
        $display("logical shifts=%b:%b", shift_left, shift_right);
        $display("banks=%b sink=%b", banks_flat, bank_sink_out);
        $finish;
    end
endmodule
