`timescale 1ns/1ps

module generated_line_semantics;
    logic clock = 0;
    logic [1:0] enable;
    wire [1:0] observed;

    for (genvar i = 0; i < 2; ++i) begin : lane
        logic state;
        always @(posedge clock) begin
            if (enable[i]) begin
                state <= 1;
            end else begin
                state <= 0;
            end
        end
        assign observed[i] = state;
    end

    initial begin
        enable = 2'b01;
        #2;
        if (!$test$plusargs("hold_clock")) clock = 1;
        #2;
        if (!$test$plusargs("hold_clock") && observed !== 2'b01) $fatal(1, "unexpected result");
        $finish;
    end

    wire [1:0] nested_mux;
    for (genvar i = 0; i < 2; ++i) begin : select_outer
        for (genvar j = 1; j < 2; ++j) begin : select_inner
            assign nested_mux[i] = (enable[i] | clock) ? 1'b1 :
                                    (enable[j] ? 1'b0 : 1'b1);
        end
    end
    always @(posedge clock) $display("nested muxes=%b", nested_mux);
    wire [1:0] indexed_mux;
    for (genvar index = 0; index < 2; ++index) begin : indexed
        assign indexed_mux[index] = (enable[(index % 2) + 0] ^ enable[0]) ?
                                     {1{enable[0]}} : clock;
    end
    always @(posedge clock) $display("indexed muxes=%b", indexed_mux);
    sequential_guards u_guards(clock, enable);
    line_control_headers u_headers(clock, enable, clock);
    concat_branch u_concat(clock, enable);
endmodule

module concat_branch(input logic clock, input logic [1:0] enable);
    wire [7:0] result;
    assign result = {
        enable, (clock ? 3'b010 : 3'b101), (enable[0] ? 3'b001 : 3'b110)
    };
    final $display("concat-branch result=%b", result);
endmodule

module sequential_guards(input logic clock, input logic [1:0] enable);
    always @(posedge clock) begin
        if ($test$plusargs("skip_guards")) begin
            $display("skip both guards");
        end else begin
            if (enable[0]) begin
                $display("first true");
            end else begin
                $display("first false");
            end
            if (enable[1]) begin
                $display("second true");
            end else begin
                $display("second false");
            end
        end
    end
endmodule

module line_control_headers(input logic clock, input logic [1:0] enable, input logic selector);
    logic [1:0] state;
    logic result;
    always @(posedge clock) begin
        if (enable[1]) begin // first_guard_header
            state <= 0;
        end else if (enable[0]) begin // line_arm_pair_header
            state <= 1;
        end else begin
            state <= 2;
        end
    end

    always @* begin
        case (selector)
            1'b0:
                case (state) // nested_case_miss_header
                    0: result = 0;
                    default: result = 1;
                endcase
            default:
                case (state) // nested_case_hit_header
                    1: result = 1;
                    default: result = 0;
                endcase
        endcase
    end
    final $display("line-control result=%b", result);
endmodule
