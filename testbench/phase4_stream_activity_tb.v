`timescale 1ns/1ps

module phase4_stream_activity_tb;
    reg clk;
    reg reset;
    reg start;
    reg data_valid;
    reg signed [31:0] data_in;

    wire ready_original;
    wire ready_iterative;
    wire done_original;
    wire done_iterative;

    FEATURE_EXTRACTION_STREAM #(.ITERATIVE_DIVIDER(0)) dut_original (
        .clk(clk), .reset(reset), .start(start),
        .data_valid(data_valid), .data_in(data_in),
        .input_ready(ready_original),
        .sum1(), .sum2(), .max1(), .max2(),
        .min1(), .min2(), .average1(), .average2(),
        .done(done_original)
    );

    FEATURE_EXTRACTION_STREAM #(.ITERATIVE_DIVIDER(1)) dut_iterative (
        .clk(clk), .reset(reset), .start(start),
        .data_valid(data_valid), .data_in(data_in),
        .input_ready(ready_iterative),
        .sum1(), .sum2(), .max1(), .max2(),
        .min1(), .min2(), .average1(), .average2(),
        .done(done_iterative)
    );

    integer transaction;
    integer k;
    reg signed [31:0] value;

    always #5 clk = ~clk;

    task send_sample;
        input signed [31:0] sample;
        begin
            while (!(ready_original && ready_iterative))
                @(negedge clk);
            data_in = sample;
            data_valid = 1'b1;
            @(negedge clk);
            data_valid = 1'b0;
        end
    endtask

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        data_valid = 0;
        data_in = 0;

        $dumpfile("simulation/phase4_stream_activity.vcd");
        $dumpvars(0, phase4_stream_activity_tb);

        repeat (3) @(negedge clk);
        reset = 0;

        for (transaction = 0; transaction < 3; transaction = transaction + 1) begin
            @(negedge clk);
            start = 1;
            @(negedge clk);
            start = 0;

            for (k = 0; k < 49; k = k + 1) begin
                case ((k + transaction) % 6)
                    0: value = 32'h80000000;
                    1: value = 32'h7fffffff;
                    2: value = -32'sd49;
                    3: value = 32'sd50;
                    4: value = 32'sd0;
                    default: value = (k * 37) - 900;
                endcase
                send_sample(value);
            end

            for (k = 0; k < 49; k = k + 1) begin
                case ((k + transaction) % 6)
                    0: value = 32'h7fffffff;
                    1: value = 32'h80000000;
                    2: value = 32'sd49;
                    3: value = -32'sd50;
                    4: value = 32'sd0;
                    default: value = 900 - (k * 29);
                endcase
                send_sample(value);
            end

            wait (done_original && done_iterative);
            @(negedge clk);
        end

        $display("PHASE4 STREAM ACTIVITY TEST COMPLETE");
        $finish;
    end

    initial begin
        #1000000;
        $display("TIMEOUT: Phase 4 stream activity");
        $finish;
    end
endmodule
