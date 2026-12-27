
`timescale 1ns/1ps

module tb_integrated_approx_mac;

    reg [36:0] input_bus;
    wire [32:0] output_bus;

    INTEGRATED_APPROX_MAC dut (
        .input_bus(input_bus),
        .output_bus(output_bus)
    );

    initial begin

        $dumpfile("simulation/mac_waveform.vcd");
        $dumpvars(0, tb_integrated_approx_mac);

        // Test 1: Approximation mode 01
        input_bus = {8'sd5, 8'sd3, 16'sd2, 2'b01, 3'b111};
        #10;

        $display("Test 1: Result = %0d, Feature = %b",
                 $signed(output_bus[31:0]), output_bus[32]);

        if ($signed(output_bus[31:0]) !== 32'sd16 ||
            output_bus[32] !== 1'b1)
            $display("TEST 1 FAILED");
        else
            $display("TEST 1 PASSED");

        // Test 2: Exact multiplication mode
        input_bus = {8'sd5, 8'sd3, 16'sd2, 2'b00, 3'b111};
        #10;

        $display("Test 2: Result = %0d", $signed(output_bus[31:0]));

        if ($signed(output_bus[31:0]) !== 32'sd17)
            $display("TEST 2 FAILED");
        else
            $display("TEST 2 PASSED");

        // Test 3: Approximation mode 10
        input_bus = {8'sd5, 8'sd3, 16'sd2, 2'b10, 3'b111};
        #10;

        $display("Test 3: Result = %0d", $signed(output_bus[31:0]));

        if ($signed(output_bus[31:0]) !== 32'sd14)
            $display("TEST 3 FAILED");
        else
            $display("TEST 3 PASSED");

        // Test 4: Approximation mode 11
        input_bus = {8'sd5, 8'sd3, 16'sd2, 2'b11, 3'b111};
        #10;

        $display("Test 4: Result = %0d", $signed(output_bus[31:0]));

        if ($signed(output_bus[31:0]) !== 32'sd10)
            $display("TEST 4 FAILED");
        else
            $display("TEST 4 PASSED");

        // Test 5: Signed multiplication
        input_bus = {-8'sd5, 8'sd3, 16'sd2, 2'b00, 3'b000};
        #10;

        $display("Test 5: Result = %0d", $signed(output_bus[31:0]));

        if ($signed(output_bus[31:0]) !== -32'sd13 ||
            output_bus[32] !== 1'b0)
            $display("TEST 5 FAILED");
        else
            $display("TEST 5 PASSED");

        $display("--------------------------------");
        $display("MAC VERIFICATION COMPLETED");
        $display("--------------------------------");

        $finish;

    end

endmodule
