`timescale 1ns/1ps

module tb_line_buffer_3x3;
    reg clk;
    reg reset;
    reg start;
    reg signed [7:0] input_data;
    reg input_valid;
    wire input_ready;
    wire window_valid;
    wire [71:0] pixel_window;
    wire [7:0] windows_processed;
    wire done;

    integer i;
    integer errors;
    integer compare_count;
    integer row_index;
    integer col_index;
    reg [71:0] expected;

    always #5 clk = ~clk;

    LINE_BUFFER_3X3 dut (
        .clk(clk), .reset(reset), .start(start),
        .input_data(input_data), .input_valid(input_valid),
        .input_ready(input_ready), .window_ready(1'b1),
        .window_valid(window_valid), .pixel_window(pixel_window),
        .windows_processed(windows_processed), .done(done)
    );
    always @(posedge clk) begin
        if (window_valid) begin
            begin
                row_index = compare_count / 14;
                col_index = compare_count % 14;
                expected = 0;
                expected[7:0] = ((row_index)*16 + (col_index)) - 128;
                expected[15:8] = ((row_index)*16 + (col_index+1)) - 128;
                expected[23:16] = ((row_index)*16 + (col_index+2)) - 128;
                expected[31:24] = ((row_index+1)*16 + (col_index)) - 128;
                expected[39:32] = ((row_index+1)*16 + (col_index+1)) - 128;
                expected[47:40] = ((row_index+1)*16 + (col_index+2)) - 128;
                expected[55:48] = ((row_index+2)*16 + (col_index)) - 128;
                expected[63:56] = ((row_index+2)*16 + (col_index+1)) - 128;
                expected[71:64] = ((row_index+2)*16 + (col_index+2)) - 128;
                if (pixel_window !== expected) begin
                    $display("FAIL: line buffer window %0d mismatch", compare_count);
                    $display("  dut=%h ref=%h", pixel_window, expected);
                    errors = errors + 1;
                end
                compare_count = compare_count + 1;
            end
        end
    end

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        input_data = 0;
        input_valid = 0;
        errors = 0;
        compare_count = 0;

        repeat (3) @(negedge clk);
        reset = 0;

        start = 1;
        @(negedge clk);
        start = 0;

        for (i = 0; i < 256; i = i + 1) begin
            while (!input_ready)
                @(negedge clk);
            input_data = i - 128;
            input_valid = 1;
            @(negedge clk);
            input_valid = 0;
        end

        wait (done);
        repeat (3) @(negedge clk);

        if (compare_count != 196)
            $display("FAIL: compared %0d windows, expected 196",
                     compare_count);
        if (windows_processed != 196)
            $display("FAIL: windows_processed=%0d", windows_processed);

        if (errors == 0 && compare_count == 196 && windows_processed == 196)
            $display("LINE BUFFER 3X3 TEST PASSED");
        else
            $display("LINE BUFFER 3X3 TEST FAILED: errors=%0d", errors);
        $finish;
    end

    initial begin
        #300000;
        $display("TIMEOUT: line buffer test");
        $finish;
    end
endmodule
