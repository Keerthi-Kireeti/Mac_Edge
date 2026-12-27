`timescale 1ns/1ps

module tb_ai_requantization;
    reg signed [31:0] accum;
    reg signed [31:0] multiplier;
    reg signed [31:0] zero_point;
    reg [1:0] mode;
    wire signed [31:0] result;
    integer errors;

    AI_REQUANTIZATION dut (
        .accum(accum),
        .multiplier_q31(multiplier),
        .zero_point(zero_point),
        .saturate_mode(mode),
        .result(result)
    );

    initial begin
        errors = 0;
        mode = 2'b01;
        zero_point = 0;
        accum = 32'd65536;
        multiplier = 32'd3407872;
        #1;
        if (result != 32'd104) begin
            $display("FAIL: requant positive");
            errors = errors + 1;
        end
        accum = -32'd65536;
        #1;
        if (result != -32'd104) begin
            $display("FAIL: requant negative");
            errors = errors + 1;
        end
        accum = 32'd100000000;
        #1;
        if (result != 32'd127) begin
            $display("FAIL: requant saturation");
            errors = errors + 1;
        end

        accum = -32'd100000000;
        #1;
        if (result != -32'sd128) begin
            $display("FAIL: requant signed minimum saturation");
            errors = errors + 1;
        end

        mode = 2'b11;
        accum = 32'd100000000;
        #1;
        if (result != 32'd255) begin
            $display("FAIL: requant unsigned maximum saturation");
            errors = errors + 1;
        end
        accum = -32'd100000000;
        #1;
        if (result != 32'd0) begin
            $display("FAIL: requant unsigned minimum saturation");
            errors = errors + 1;
        end
        accum = 0;
        #1;
        if (result != 0) begin
            $display("FAIL: requant zero input");
            errors = errors + 1;
        end

        mode = 2'b10;
        accum = 32'sh7fffffff;
        multiplier = 32'sh7fffffff;
        zero_point = 10;
        #1;
        if (result != 32'sh7fffffff) begin
            $display("FAIL: requant INT32 positive saturation");
            errors = errors + 1;
        end
        accum = -32'sh80000000;
        zero_point = -10;
        #1;
        if (result != -32'sd2147483648) begin
            $display("FAIL: requant INT32 negative saturation");
            errors = errors + 1;
        end

        if (errors == 0)
            $display("AI REQUANTIZATION TEST PASSED");
        else
            $display("AI REQUANTIZATION TEST FAILED: errors=%0d", errors);
        $finish;
    end
endmodule
