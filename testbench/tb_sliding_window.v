
`timescale 1ns/1ps

module tb_sliding_window;

    reg clk = 0;
    reg reset = 0;
    reg start = 0;
    reg window_ready = 1;

    wire [71:0] pixel_window;

    wire [3:0] window_x;
    wire [3:0] window_y;

    wire window_valid;
    wire done;

    integer window_count = 0;
    integer errors = 0;

    SLIDING_WINDOW dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .window_ready(window_ready),

        .pixel_window(pixel_window),

        .window_x(window_x),
        .window_y(window_y),

        .window_valid(window_valid),
        .done(done)
    );

    always #5 clk = ~clk;

    // Check first and final windows.
    always @(posedge clk) begin

        if (window_valid && window_ready) begin

            if (window_count == 0) begin

                if (
                    $signed(pixel_window[7:0]) != -128 ||
                    $signed(pixel_window[15:8]) != -127 ||
                    $signed(pixel_window[23:16]) != -126 ||
                    $signed(pixel_window[31:24]) != -112 ||
                    $signed(pixel_window[39:32]) != -111 ||
                    $signed(pixel_window[47:40]) != -110 ||
                    $signed(pixel_window[55:48]) != -96 ||
                    $signed(pixel_window[63:56]) != -95 ||
                    $signed(pixel_window[71:64]) != -94
                ) begin
                    $display("FIRST WINDOW FAILED");
                    errors = errors + 1;
                end
                else begin
                    $display("FIRST WINDOW PASSED");
                end

            end

            if (window_count == 195) begin

                if (
                    $signed(pixel_window[7:0]) != 93 ||
                    $signed(pixel_window[15:8]) != 94 ||
                    $signed(pixel_window[23:16]) != 95 ||
                    $signed(pixel_window[31:24]) != 109 ||
                    $signed(pixel_window[39:32]) != 110 ||
                    $signed(pixel_window[47:40]) != 111 ||
                    $signed(pixel_window[55:48]) != 125 ||
                    $signed(pixel_window[63:56]) != 126 ||
                    $signed(pixel_window[71:64]) != 127
                ) begin
                    $display("LAST WINDOW FAILED");
                    errors = errors + 1;
                end
                else begin
                    $display("LAST WINDOW PASSED");
                end

            end

            window_count = window_count + 1;

        end
    end

    initial begin

        $dumpfile("simulation/sliding_window.vcd");
        $dumpvars(0, tb_sliding_window);

        reset = 1;
        #20;

        @(negedge clk);
        reset = 0;
        start = 1;

        @(negedge clk);
        start = 0;

        wait(done == 1);
        #1;

        $display("--------------------------------");
        $display("TOTAL WINDOWS = %0d", window_count);
        $display("TOTAL ERRORS  = %0d", errors);

        if (window_count == 196 && errors == 0)
            $display("SLIDING WINDOW TEST PASSED");
        else
            $display("SLIDING WINDOW TEST FAILED");

        $display("--------------------------------");

        #20;
        $finish;

    end

endmodule
