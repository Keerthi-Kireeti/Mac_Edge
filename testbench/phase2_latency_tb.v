`timescale 1ns/1ps

module phase2_latency_tb;

    reg clk;
    reg reset;
    reg start;
    reg data_valid;
    reg signed [31:0] data_in;

    wire ready_o, ready_i, done_o, done_i;

    FEATURE_EXTRACTION_STREAM #(.ITERATIVE_DIVIDER(0)) dut_original (
        .clk(clk), .reset(reset), .start(start),
        .data_valid(data_valid), .data_in(data_in),
        .input_ready(ready_o),
        .sum1(), .sum2(), .max1(), .max2(),
        .min1(), .min2(), .average1(), .average2(),
        .done(done_o)
    );

    FEATURE_EXTRACTION_STREAM #(.ITERATIVE_DIVIDER(1)) dut_iterative (
        .clk(clk), .reset(reset), .start(start),
        .data_valid(data_valid), .data_in(data_in),
        .input_ready(ready_i),
        .sum1(), .sum2(), .max1(), .max2(),
        .min1(), .min2(), .average1(), .average2(),
        .done(done_i)
    );

    integer k;
    integer cycles_o;
    integer cycles_i;
    integer filter1_o;
    integer filter1_i;
    integer filter2_o;
    integer filter2_i;
    reg prev_o_done;
    reg prev_i_done;

    always #5 clk = ~clk;

    task launch;
        begin
            @(negedge clk);
            start = 1'b1;
            cycles_o = 0;
            cycles_i = 0;
            filter1_o = 0;
            filter1_i = 0;
            filter2_o = 0;
            filter2_i = 0;
            prev_o_done = 0;
            prev_i_done = 0;
            @(negedge clk);
            start = 1'b0;
        end
    endtask

    task send_original_sample;
        input signed [31:0] value;
        begin
            while (!ready_o)
                @(negedge clk);
            data_in = value;
            data_valid = 1'b1;
            @(negedge clk);
            data_valid = 1'b0;
            data_in = 32'sd0;
        end
    endtask

    task send_iterative_sample;
        input signed [31:0] value;
        begin
            while (!ready_i)
                @(negedge clk);
            data_in = value;
            data_valid = 1'b1;
            @(negedge clk);
            data_valid = 1'b0;
            data_in = 32'sd0;
        end
    endtask

    always @(posedge clk) begin
        if (!reset) begin
            if (dut_original.state == 3'd1 || dut_original.state == 3'd3 ||
                dut_original.state == 3'd4)
                cycles_o = cycles_o + 1;
            if (dut_iterative.state == 3'd1 || dut_iterative.state == 3'd2 ||
                dut_iterative.state == 3'd3 || dut_iterative.state == 3'd4)
                cycles_i = cycles_i + 1;

            if (dut_original.state == 3'd3 && filter1_o == 0)
                filter1_o = cycles_o;
            if (dut_original.state == 3'd4 && filter2_o == 0)
                filter2_o = cycles_o;
            if (dut_iterative.state == 3'd3 && filter1_i == 0)
                filter1_i = cycles_i;
            if (dut_original.done && filter2_o == 0)
                filter2_o = cycles_o;
            if (dut_iterative.done && filter2_i == 0)
                filter2_i = cycles_i;

            prev_o_done = done_o;
            prev_i_done = done_i;
        end
    end

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        data_valid = 0;
        data_in = 0;

        repeat (3) @(negedge clk);
        reset = 0;

        // Isolate and measure original.
        launch();
        for (k = 0; k < 49; k = k + 1)
            send_original_sample(k);
        for (k = 0; k < 49; k = k + 1)
            send_original_sample(k + 49);
        wait (done_o);

        $display("ORIGINAL_DONE_AT_CYCLE=%0d F1_END_STATE_CYCLE=%0d F2_END_STATE_CYCLE=%0d",
                 cycles_o, filter1_o, filter2_o);

        repeat (3) @(negedge clk);
        reset = 1;
        repeat (2) @(negedge clk);
        reset = 0;

        // Isolate and measure iterative.
        launch();
        for (k = 0; k < 49; k = k + 1)
            send_iterative_sample(k);
        for (k = 0; k < 49; k = k + 1)
            send_iterative_sample(k + 49);
        wait (done_i);

        $display("ITERATIVE_DONE_STATE_CYCLES=%0d F1_END_STATE_CYCLE=%0d F2_END_STATE_CYCLE=%0d",
                 cycles_i, filter1_i, filter2_i);
        $finish;
    end

    initial begin
        #300000;
        $display("TIMEOUT");
        $finish;
    end

endmodule
