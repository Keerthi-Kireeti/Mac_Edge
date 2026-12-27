
`timescale 1ns/1ps

module tb_maxpool2x2;

    reg signed [31:0] pixel0;
    reg signed [31:0] pixel1;
    reg signed [31:0] pixel2;
    reg signed [31:0] pixel3;

    wire signed [31:0] pooled_value;

    integer errors = 0;

    MAXPOOL2X2 dut (
        .pixel0(pixel0),
        .pixel1(pixel1),
        .pixel2(pixel2),
        .pixel3(pixel3),
        .pooled_value(pooled_value)
    );

    initial begin

        // Test 1
        pixel0 = 1;
        pixel1 = 5;
        pixel2 = 3;
        pixel3 = 2;
        #10;

        if (pooled_value == 5)
            $display("TEST 1 PASSED");
        else begin
            $display("TEST 1 FAILED");
            errors = errors + 1;
        end

        // Test 2: Negative values
        pixel0 = -10;
        pixel1 = -3;
        pixel2 = -7;
        pixel3 = -8;
        #10;

        if (pooled_value == -3)
            $display("TEST 2 PASSED");
        else begin
            $display("TEST 2 FAILED");
            errors = errors + 1;
        end

        // Test 3: Positive values
        pixel0 = 100;
        pixel1 = 90;
        pixel2 = 110;
        pixel3 = 105;
        #10;

        if (pooled_value == 110)
            $display("TEST 3 PASSED");
        else begin
            $display("TEST 3 FAILED");
            errors = errors + 1;
        end

        // Test 4: Mixed values
        pixel0 = -20;
        pixel1 = 7;
        pixel2 = -5;
        pixel3 = 3;
        #10;

        if (pooled_value == 7)
            $display("TEST 4 PASSED");
        else begin
            $display("TEST 4 FAILED");
            errors = errors + 1;
        end

        $display("-----------------------------");
        $display("TOTAL ERRORS = %0d", errors);

        if (errors == 0)
            $display("MAXPOOL TEST PASSED");
        else
            $display("MAXPOOL TEST FAILED");

        $display("-----------------------------");

        $finish;

    end

endmodule
