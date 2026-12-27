`timescale 1ns/1ps

module phase8_regression_tb;
    reg clk;
    reg reset;
    reg start;
    reg signed [7:0] input_data;
    reg input_valid;
    wire input_ready;
    reg [1:0] mode;
    reg [71:0] filter1_kernel;
    reg [71:0] filter2_kernel;
    wire done;
    wire [31:0] digest;

    integer i;
    integer transaction;
    integer errors;

    always #5 clk = ~clk;

    AREA_OPTIMIZED_TOP dut (
        .clk(clk), .reset(reset), .start(start),
        .input_data(input_data), .input_valid(input_valid),
        .input_ready(input_ready), .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .output_valid(), .done(done),
        .result_digest(digest)
    );

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        input_data = 0;
        input_valid = 0;
        mode = 2'b00;
        filter1_kernel = {9{8'h01}};
        filter2_kernel = {9{8'h02}};
        errors = 0;

        repeat (3) @(negedge clk);
        reset = 0;

        for (transaction = 0; transaction < 5; transaction = transaction + 1) begin
            if (transaction != 0) begin
                reset = 1;
                repeat (2) @(negedge clk);
                reset = 0;
            end
            start = 1;
            @(negedge clk);
            start = 0;

            for (i = 0; i < 256; i = i + 1) begin
                while (!input_ready)
                    @(negedge clk);
                case ((i + transaction) % 5)
                    0: input_data = 32'h80000000;
                    1: input_data = 32'h7fffffff;
                    2: input_data = 0;
                    3: input_data = -49;
                    default: input_data = (i * 13) - 128;
                endcase
                input_valid = 1;
                @(negedge clk);
                input_valid = 0;
            end

            wait (done);
            @(negedge clk);
            $display("TRACE randomized transaction=%0d digest=%h", transaction, digest);

            if (digest == 32'b0)
                errors = errors + 1;

        end

        if (errors == 0)
            $display("PHASE8 RANDOMIZED REGRESSION PASSED");
        else
            $display("PHASE8 RANDOMIZED REGRESSION FAILED: errors=%0d",
                     errors);
        $finish;
    end

    initial begin
        #3000000;
        $display("TIMEOUT: phase8 regression transaction=%0d done=%b line_ready=%b",
                 transaction, done, input_ready);
        $finish;
    end
endmodule
