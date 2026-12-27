
`timescale 1ns/1ps

module tb_mac_accumulator;

    reg clk = 0;
    reg reset = 0;
    reg clear = 0;
    reg accumulate = 0;

    reg signed [7:0] x;
    reg signed [7:0] w;
    reg [1:0] mode;

    wire signed [31:0] accumulator;

    APPROX_MAC_ACCUMULATOR dut (
        .clk(clk),
        .reset(reset),
        .clear(clear),
        .accumulate(accumulate),
        .x(x),
        .w(w),
        .mode(mode),
        .accumulator(accumulator)
    );

    always #5 clk = ~clk;

    initial begin
        $dumpfile("simulation/mac_accumulator.vcd");
        $dumpvars(0, tb_mac_accumulator);

        reset = 1;
        #10;
        reset = 0;

        // Test 1: 5*3 = 15
        x = 5;
        w = 3;
        mode = 2'b00;
        accumulate = 1;
        #10;

        // Test 2: Add 2*4 = 8
        x = 2;
        w = 4;
        mode = 2'b00;
        #10;

        accumulate = 0;
        #1;

        if (accumulator == 23)
            $display("TEST 1 PASSED: Accumulator = %0d", accumulator);
        else
            $display("TEST 1 FAILED: Accumulator = %0d", accumulator);

        // Test 3: Clear accumulator
        clear = 1;
        #10;
        clear = 0;

        // Test 4: Approximate mode 01: 5*3 becomes 14
        x = 5;
        w = 3;
        mode = 2'b01;
        accumulate = 1;
        #10;

        accumulate = 0;
        #1;

        if (accumulator == 14)
            $display("TEST 2 PASSED: Approximate result = %0d", accumulator);
        else
            $display("TEST 2 FAILED: Approximate result = %0d", accumulator);

        $display("ACCUMULATOR VERIFICATION COMPLETED");

        #10;
        $finish;
    end

endmodule
