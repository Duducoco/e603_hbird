`timescale 1ns/1ps

module mixed_branch(input logic clock, read_en, write_en, select,
                    input logic [1:0] a, b, output logic [1:0] q);
    wire [1:0] masked =
        select ? {2{1'b0}} : a;
    always @(posedge clock) begin
        if (read_en) begin
            q <= 0;
        end else if (write_en) begin
            q <= select ? a : b;
        end
    end
    always @(negedge clock) $display("masked=%b", masked);
endmodule

module condition_pin_sink(input logic data0, data1, output logic y, z);
    assign y = data0;
    assign z = data1;
endmodule

module generated_condition(input logic [1:0] clock, input logic left, right, output logic [1:0] result);
    for (genvar index = 0; index < 2; index++) begin : gates
        always @(posedge clock[index]) result[index] <= left & right;
    end
endmodule

module generated_group(input logic [1:0] left, right, input logic enable, output wire [1:0] result);
    for (genvar index = 0; index < 2; index++) begin : lanes
        assign result[index] =
            (left[(index + 2) % 2] | right[index])
            & enable;
    end
endmodule

module compare_operand(input logic [7:0] burst_len, input logic beat, output wire last);
    assign last = beat
        | (burst_len == 8'd0);
    wire is_four = burst_len == 8'd4;
    wire invalid_packet = beat & (burst_len != 8'h04);
    always @(last) $display("standalone=%b gated=%b", is_four, invalid_packet);
endmodule

module nested_bitwise(input logic enable, left, right, output wire result);
    assign result = enable & ((left & ~right) | (~left & right));
endmodule

module negated_compare(input logic enable, input logic [1:0] left, right, output wire result);
    assign result = enable & ~(left == right);
endmodule

module generated_negated_compare(input logic enable, input logic [1:0] left, right,
                                 output wire [1:0] result);
    if (1) begin : fifo
        wire [1:0] wdata = left;
        wire [1:0] rdata = right;
        if (1) begin : select_lane
            for (genvar lane = 0; lane < 2; lane++) begin : lanes
                assign result[lane] = enable & ~(wdata[lane] == rdata[lane]);
            end
        end
    end
endmodule

module generated_xor(input logic [1:0] left, right, output wire [1:0] result);
    for (genvar index = 0; index < 2; index++) begin : lanes
        wire a = left[index];
        wire b = right[index];
        assign result[index] = a ^ b;
    end
endmodule

module parameter_index_xor #(parameter INDEX = 1)
    (input logic [INDEX:0] left, right, output wire result);
    assign result = left[INDEX] ^ right[INDEX];
endmodule

module nested_logical(input logic enable, left, right, output wire result);
    assign result = enable && (left || right);
endmodule

module decimal_index_condition(input logic [5:0] data, output wire result);
    assign result = data[00] | data[01] | data[02]
                  | data[03] | data[04] | data[05];
endmodule

module reduction_condition #(parameter WIDTH = 2)
    (input logic [WIDTH-1:0] request, grant, input logic enable, output wire result);
    assign result = (|request) & (~(|(request & grant))) & enable;
endmodule

module parameter_constant_compare #(parameter WIDTH = 4, LIMIT = 2)
    (input logic [WIDTH-1:0] value, input logic enable, output wire [2:0] result);
    assign result[0] = value == {WIDTH{1'b1}};
    assign result[1] = ~(value == LIMIT[WIDTH-1:0]);
    assign result[2] = enable | (~(value == {WIDTH{1'b0}}));
endmodule

module generated_array_compare(input logic [1:0] first, second, third,
                               input logic enable, qualify, output wire [1:0] result);
    wire [1:0] operands [4:2];
    assign operands[2] = first;
    assign operands[3] = second;
    assign operands[4] = third;
    for (genvar lane = 0; lane < 2; lane++) begin : compare_lanes
        assign result[lane] = ((operands[2] == operands[lane + 3]) & enable)
                             & (~qualify & (first[0] & ~first[1]));
    end
endmodule

module generated_xnor_compare(input logic [1:0] data, tags, masks,
                              input logic tag, enable, qualify, rhs,
                              output wire [1:0] result);
    for (genvar lane = 0; lane < 2; lane++) begin : compare_lanes
        assign result[lane] = ((tag == tags[lane]) & (masks[lane] & enable))
                             & (!(data[lane] ^ rhs)) & qualify;
    end
endmodule

module generated_param_compare(input logic [1:0] code, input logic enable,
                               output wire [1:0] result);
    localparam WIDTH = 2;
    for (genvar lane = 0; lane < 2; lane++) begin : param_lanes
        assign result[lane] = enable & (code[WIDTH-1:0] == lane[WIDTH-1:0]);
    end
endmodule

module generated_array_bits(input logic [1:0] left, right, output wire [1:0] result);
    wire [3:2] operands [6:5];
    assign operands[5] = left;
    assign operands[6] = right;
    for (genvar lane = 0; lane < 2; lane++) begin : bit_lanes
        assign result[lane] = operands[5][lane + 2] | operands[6][lane + 2];
    end
endmodule

module parameterized_compare #(parameter WIDTH = 2)
    (input wire [WIDTH-1:0] code, input wire enable, output wire [WIDTH-1:0] result);
    for (genvar lane = 0; lane < WIDTH; lane++) begin : param_lanes
        assign result[lane] = enable & (code == lane[WIDTH-1:0]);
    end
endmodule

module parameter_slice_compare #(parameter WIDTH = 2, VALUE = 1)
    (input wire [WIDTH-1:0] code, input wire enable, output wire result);
    assign result = enable & (code == VALUE[WIDTH-1:0]);
endmodule

module indexed_child_compare #(parameter IRQ_ID = 0, IRQ_WIDTH = 5)
    (input wire [IRQ_WIDTH-1:0] code, input wire enable, qualify, output wire result);
    wire matched = enable & qualify & (code == IRQ_ID[IRQ_WIDTH-1:0]);
    assign result = matched;
endmodule

module indexed_parent_compare #(parameter IRQ_WIDTH = 2)
    (input wire [IRQ_WIDTH-1:0] code, input wire enable, qualify, output wire [1:0] result);
    for (genvar irq = 0; irq < 2; irq++) begin : irqs
        if (irq == 0) begin : primary
            indexed_child_compare #(.IRQ_ID(irq), .IRQ_WIDTH(IRQ_WIDTH))
                u_primary(code, enable, qualify, result[irq]);
        end else begin : secondary
            indexed_child_compare #(.IRQ_ID(irq), .IRQ_WIDTH(IRQ_WIDTH))
                u_secondary(code, enable, qualify, result[irq]);
        end
    end
endmodule

module condition_semantics;
    logic known_zero, unknown_value, pulse;
    wire known_result = known_zero | pulse;
    wire unknown_result = unknown_value | pulse;
    wire ordinary = pulse ? known_zero : 1'b1;
    logic mixed_a, mixed_b, shared_a, shared_b;
    logic mixed_clk, shared_clk;
    logic mixed_result, shared_result;
    logic xor_result;
    always @(posedge mixed_clk) mixed_result <= mixed_a & mixed_b;
    always @(posedge mixed_clk) xor_result <= mixed_a ^ mixed_b;
    always @(posedge shared_clk) shared_result <= shared_a & shared_b;
    wire [1:0] selects = 2'b10;
    wire [1:0] outputs;
    wire inverted_select_result = selects[1] & (~pulse);
    logic [1:0] compare_input;
    wire multiline = (
        pulse
        | compare_input[0]
        | known_zero
    );
    wire zero_select = (compare_input == 0) ? pulse : known_zero;
    wire nested = pulse ? (known_zero ? compare_input[0] : compare_input[1]) : 1'b0;
    logic select_a, select_b, always_first, always_second;
    logic [1:0] nested_guard_result, first_guard_result;
    wire [1:0] mixed_branch_result;
    mixed_branch u_mixed_branch(mixed_clk, select_a, mixed_b, pulse,
                                compare_input, 2'b01, mixed_branch_result);
    wire pin0, pin1;
    wire [1:0] generated_result;
    generated_condition u_generated ({shared_clk, mixed_clk}, mixed_a, mixed_b, generated_result);
    wire [1:0] group_result;
    generated_group u_group ({known_zero, mixed_a}, {known_zero, mixed_b}, pulse, group_result);
    wire compare_operand_result;
    compare_operand u_compare ({7'b0, compare_input[0]}, pulse, compare_operand_result);
    wire nested_bitwise_result;
    nested_bitwise u_nested_bits (pulse, mixed_a, mixed_b, nested_bitwise_result);
    wire negated_compare_result;
    negated_compare u_negated_compare (pulse, {known_zero, mixed_a}, {known_zero, mixed_b},
                                       negated_compare_result);
    wire [1:0] generated_negated_result;
    generated_negated_compare u_generated_negated (pulse, {known_zero, mixed_a},
                                                    {known_zero, mixed_b}, generated_negated_result);
    wire [1:0] generated_xor_result;
    generated_xor u_xor ({known_zero, mixed_a}, {known_zero, mixed_b}, generated_xor_result);
    wire [1:0] index_xor_result;
    parameter_index_xor #(1) u_index_one ({known_zero, mixed_a}, {known_zero, mixed_b}, index_xor_result[0]);
    parameter_index_xor #(2) u_index_two ({mixed_a, known_zero, known_zero},
                                         {mixed_b, known_zero, known_zero}, index_xor_result[1]);
    logic logical_enable, logical_left, logical_right;
    wire nested_logical_result;
    wire decimal_index_result;
    decimal_index_condition u_decimal_index({compare_input, mixed_a, mixed_b, pulse, known_zero},
                                            decimal_index_result);
    wire [1:0] reduction_result;
    reduction_condition #(1) u_reduction_one(mixed_a, mixed_b, pulse, reduction_result[0]);
    reduction_condition #(2) u_reduction_two(compare_input, 2'b11, pulse, reduction_result[1]);
    nested_logical u_nested_logical(logical_enable, logical_left, logical_right,
                                   nested_logical_result);
    wire [2:0] constant_compare_short, constant_compare_long;
    parameter_constant_compare #(2, 6) u_constant_short(compare_input, pulse, constant_compare_short);
    parameter_constant_compare #(3, 3) u_constant_long({known_zero, compare_input}, pulse,
                                                       constant_compare_long);
    initial begin
        {logical_enable, logical_left, logical_right} = 3'b000;
        #1 {logical_enable, logical_left, logical_right} = 3'b001;
        #1 {logical_enable, logical_left, logical_right} = 3'b100;
        #1 {logical_enable, logical_left, logical_right} = 3'b110;
    end
    wire [1:0] array_compare_result;
    generated_array_compare u_array_compare (2'b00, {known_zero, mixed_a}, 2'b01, pulse,
                                           known_zero, array_compare_result);
    wire [1:0] xnor_compare_result;
    generated_xnor_compare u_xnor_compare ({known_zero, mixed_a}, {mixed_b, known_zero},
                                           2'b11, known_zero, pulse, mixed_b, mixed_b,
                                           xnor_compare_result);
    wire [1:0] param_compare_result;
    generated_param_compare u_param_compare ({known_zero, mixed_a}, pulse, param_compare_result);
    wire [1:0] array_bits_result;
    generated_array_bits u_array_bits ({known_zero, mixed_a}, {known_zero, mixed_b}, array_bits_result);
    wire [1:0] width_two_result;
    wire [2:0] width_three_result;
    parameterized_compare #(2) u_width_two ({known_zero, mixed_a}, pulse, width_two_result);
    parameterized_compare #(3) u_width_three ({known_zero, mixed_a, known_zero}, pulse, width_three_result);
    wire param_slice_two, param_slice_three;
    parameter_slice_compare #(2, 1) u_param_slice_two ({known_zero, mixed_a}, pulse, param_slice_two);
    parameter_slice_compare #(3, 7) u_param_slice_three ({known_zero, mixed_a, known_zero}, pulse, param_slice_three);
    wire [1:0] irq_two, irq_three;
    indexed_parent_compare #(2) u_irq_two ({known_zero, mixed_a}, pulse, mixed_b, irq_two);
    indexed_parent_compare #(3) u_irq_three ({known_zero, mixed_a, known_zero}, pulse, mixed_b, irq_three);
    wire mixed_combinational;
    assign mixed_combinational = known_zero
        | (pulse & compare_input[1])
        | (pulse & compare_input[0]);
    condition_pin_sink
        u_pin_sink (
            .data0(pulse ? compare_input[1] : known_zero),
            .data1(pulse & known_zero),
            .y(pin0), .z(pin1)
        );
    always @(posedge mixed_clk)
        if (select_a == 1'b1)
            nested_guard_result <= 0;
        else if (select_b == 1'b1)
            nested_guard_result <= 1;
        else
            nested_guard_result <= 2;

    always @(posedge mixed_clk)
        if (always_first == 1'b1)
            first_guard_result <= 0;
        else if (always_second == 1'b1)
            first_guard_result <= 1;
        else
            first_guard_result <= 2;

    for (genvar i = 0; i < 2; i = i + 1) begin : muxes
        assign outputs[i] = selects[i] ? pulse : known_zero;
    end

    wire scoped_result;
    if (1) begin : scoped
        wire scoped_a = known_zero;
        wire scoped_b = pulse;
        assign scoped_result = scoped_a | scoped_b;
    end

    initial begin
        known_zero = 0;
        pulse = 0;
        compare_input = 0;
        {select_a, select_b, always_first, always_second} = 4'b1010;
        {mixed_clk, shared_clk} = 0;
        {mixed_a, mixed_b} = 2'b01;
        {shared_a, shared_b} = 2'b00;
        #2;
        pulse = 1;
        compare_input = 2'b10;
        {mixed_clk, shared_clk} = 2'b11;
        #1;
        {mixed_clk, shared_clk} = 0;
        {mixed_a, mixed_b} = 2'b10;
        {select_a, select_b} = 0;
        #1 mixed_clk = 1;
        #1 mixed_clk = 0;
        {mixed_a, mixed_b} = 2'b11;
        {shared_a, shared_b} = 2'b11;
        #1 {mixed_clk, shared_clk} = 2'b11;
        #2 $display("known=%b unknown=%b ordinary=%b outputs=%b mixed=%b shared=%b inverted=%b",
                    known_result, unknown_result, ordinary, outputs, mixed_result, shared_result,
                    inverted_select_result);
        $display("zero_select=%b nested=%b scoped=%b xor=%b", zero_select, nested, scoped_result, xor_result);
        $display("nested_guard=%b first_guard=%b mixed_branch=%b",
                 nested_guard_result, first_guard_result, mixed_branch_result);
        $display("pins=%b%b multiline=%b mixed_combinational=%b generated=%b group=%b",
                 pin0, pin1, multiline, mixed_combinational, generated_result, group_result);
        $display("compare_operand=%b", compare_operand_result);
        $display("nested_bitwise=%b", nested_bitwise_result);
        $display("negated_compare=%b", negated_compare_result);
        $display("generated_negated=%b", generated_negated_result);
        $display("generated_xor=%b", generated_xor_result);
        $display("index_xor=%b", index_xor_result);
        $display("nested_logical=%b", nested_logical_result);
        $display("decimal_index=%b", decimal_index_result);
        $display("reduction=%b", reduction_result);
        $display("constant_compare=%b:%b", constant_compare_short, constant_compare_long);
        $display("array_compare=%b", array_compare_result);
        $display("xnor_compare=%b", xnor_compare_result);
        $display("param_compare=%b", param_compare_result);
        $display("array_bits=%b", array_bits_result);
        $display("parameterized=%b:%b", width_two_result, width_three_result);
        $display("parameter slices=%b:%b", param_slice_two, param_slice_three);
        $display("indexed comparisons=%b:%b", irq_two, irq_three);
        #2 $finish;
    end
endmodule
