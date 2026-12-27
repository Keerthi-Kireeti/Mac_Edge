`timescale 1ns/1ps

module tb_sequential_two_filter_conv;
    reg clk;
    reg reset;
    reg start;
    reg [1:0] mode;
    reg [71:0] filter1_kernel;
    reg [71:0] filter2_kernel;
    reg window_valid;
    reg [71:0] pixel_window;
    wire window_ready;
    reg conv_ready;
    wire conv_valid;
    wire signed [31:0] conv1_data;
    wire signed [31:0] conv2_data;
    wire [7:0] windows_processed;
    wire done;

    reg ref1_start;
    reg ref2_start;
    wire [71:0] ref_pixel_window;
    wire signed [31:0] ref1_data;
    wire signed [31:0] ref2_data;
    wire ref1_done;
    wire ref2_done;

    integer i;
    integer j;
    integer errors;
    integer passed_windows;

    always #5 clk = ~clk;

    SEQUENTIAL_TWO_FILTER_CONV dut (
        .clk(clk), .reset(reset), .start(start), .mode(mode),
        .filter1_kernel(filter1_kernel), .filter2_kernel(filter2_kernel),
        .window_valid(window_valid), .pixel_window(pixel_window),
        .window_ready(window_ready), .conv_ready(conv_ready),
        .conv_valid(conv_valid), .conv1_data(conv1_data),
        .conv2_data(conv2_data), .windows_processed(windows_processed),
        .done(done)
    );

    CONV3X3_ENGINE ref1 (
        .clk(clk), .reset(reset), .start(ref1_start),
        .pixel_window(pixel_window), .weight_kernel(filter1_kernel),
        .mode(mode), .conv_result(ref1_data), .done(ref1_done)
    );

    CONV3X3_ENGINE ref2 (
        .clk(clk), .reset(reset), .start(ref2_start),
        .pixel_window(pixel_window), .weight_kernel(filter2_kernel),
        .mode(mode), .conv_result(ref2_data), .done(ref2_done)
    );

    task feed_window;
        input [71:0] window;
        integer c;
        begin
            while (!window_ready)
                @(negedge clk);
            pixel_window = window;
            window_valid = 1;
            ref1_start = 1;
            ref2_start = 1;
            @(negedge clk);
            window_valid = 0;
            ref1_start = 0;
            ref2_start = 0;

            wait (ref1_done && ref2_done);
            while (!conv_valid)
                @(negedge clk);

            if (conv1_data != ref1_data || conv2_data != ref2_data) begin
                $display("FAIL: window convolution mismatch");
                $display("  dut=(%0d,%0d) ref=(%0d,%0d)",
                         conv1_data, conv2_data, ref1_data, ref2_data);
                errors = errors + 1;
            end
            passed_windows = passed_windows + 1;
        end
    endtask

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        mode = 2'b00;
        filter1_kernel = {9{8'h01}};
        filter2_kernel = {9{8'h02}};
        window_valid = 0;
        pixel_window = 0;
        conv_ready = 1;
        ref1_start = 0;
        ref2_start = 0;
        errors = 0;
        passed_windows = 0;

        repeat (3) @(negedge clk);
        reset = 0;
        start = 1;
        @(negedge clk);
        start = 0;

        for (i = 0; i < 196; i = i + 1) begin
            pixel_window = 0;
            for (j = 0; j < 9; j = j + 1)
                pixel_window[j*8 +: 8] = i + j;
            feed_window(pixel_window);
        end

        wait (done);
        if (passed_windows == 196 && errors == 0)
            $display("SEQUENTIAL TWO-FILTER CONV TEST PASSED");
        else
            $display("SEQUENTIAL TWO-FILTER CONV FAILED: errors=%0d",
                     errors);
        $finish;
    end

    initial begin
        #1000000;
        $display("TIMEOUT: sequential convolution test");
        $finish;
    end
endmodule
