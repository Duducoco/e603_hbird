`timescale 1ns/1ps

module loop_line_semantics;
    int count;
    logic [3:0] data, visited, empty;
    int i, j;
    always @* begin
        visited = 0;
        for (i = 0; i < count; i = i + 1) begin
            visited[i] = data[i];
        end
    end
    always @* begin
        empty = 0;
        for (j = 0; j < count - 2; j = j + 1) begin
            empty[j] = data[j];
        end
    end
    logic [3:0] left_result, right_result;
    int k;
    always @* begin
        left_result = 0;
        right_result = 0;
        for (k = 0; k < count; k = k + 1) begin
            left_result[k] = data[k];
            right_result[k] = ~data[k];
        end
    end
    initial begin
        count = 0;
        data = 4'b1111;
        #1 count = 2;
        #1;
        if (visited !== 4'b0011 || empty !== 0 || left_result !== visited || right_result !== 0) $fatal(1);
        $finish;
    end
    logic copy, inverted, single;
    if (1) begin : generated
        always @* begin : copy_PROC
            copy = data[0];
            inverted = ~data[0];
        end
        always @* begin : single_PROC
            single = data[1];
        end
    end
    initial begin
        #1;
        if ({copy, inverted, single} !== 3'b101) $fatal(1);
    end
    function automatic logic transform(input logic x);
        transform = ~x;
    endfunction
    function automatic logic [3:0] repeat_data(input logic [3:0] x, input int n);
        int index;
        for (index = 0; index < n; index = index + 1) begin
            repeat_data[index] = x[index];
        end
    endfunction
    function automatic logic unused_body(input logic n);
        int index;
        for (index = 0; index < int'(n); index = index + 1) begin
            unused_body = n;
        end
    endfunction
    wire transformed = transform(inverted);
    wire [3:0] repeated = repeat_data(data, count);
    wire uninitialized = unused_body(inverted);
    initial begin
        #1.5;
        if (transformed !== 1'b1 || repeated[1:0] !== 2'b11) $fatal(1);
        $display("unused_body=%b", uninitialized);
    end
    logic [3:0] guarded;
    int q;
    always @* begin
        guarded = 0;
        for (q = 0; q < count; q = q + 1) begin
            if (!data[q]) begin
                guarded[q] = 1;
            end
        end
    end
    initial begin
        #1.5;
        if (guarded !== 0) $fatal(1);
    end
endmodule
