`timescale 1ns/1ps

module tb_ai_fully_connected;
    reg clk;
    reg reset;
    reg start;
    reg [1:0] precision_mode;
    reg [10815:0] features;
    reg [108159:0] weights;
    reg [319:0] biases;
    reg [319:0] multipliers;
    wire signed [31:0] logits;
    wire [3:0] predicted;
    wire done;
    wire [13:0] weight_address;
    wire [3:0] bias_address;
    wire [7:0] weight_data;
    wire [31:0] bias_data;
    wire [10:0] feature_address;
    wire [7:0] feature_data;
    integer errors;

    always #5 clk = ~clk;

    assign weight_data = weights[weight_address*8 +: 8];
    assign bias_data = biases[bias_address*32 +: 32];
    assign feature_data = features[feature_address*8 +: 8];

    AI_FULLY_CONNECTED dut (
        .clk(clk), .reset(reset), .start(start),
        .precision_mode(precision_mode),
        .feature_data(feature_data), .weight_data(weight_data),
        .bias_data(bias_data), .requant_multipliers_flat(multipliers),
        .input_zero_point(8'd0), .zero_point(32'd0), .logits(logits),
        .weight_address(weight_address), .bias_address(bias_address),
        .feature_address(feature_address),
        .predicted_class(predicted), .done(done)
    );

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        precision_mode = 0;
        features = 0;
        weights = 0;
        biases = 0;
        multipliers = {10{32'd1073741824}};
        biases[7*32 +: 32] = 32'd200;
        errors = 0;

        repeat (3) @(negedge clk);
        reset = 0;
        start = 1;
        @(negedge clk);
        start = 0;

        wait (done);
        if (predicted != 4'd7) begin
            $display("FC baseline prediction mismatch: got=%0d", predicted);
            errors = errors + 1;
        end

        @(posedge clk);
        @(negedge clk);
        // Verify all four precision modes in the CNN's serial FC MAC.
        features[7:0] = 8'd1;
        weights[7*1352*8 +: 8] = 8'd3;
        biases = 0;
        precision_mode = 2'b00;
        start = 1;
        @(negedge clk);
        start = 0;
        wait (done);
        if (dut.class_logits[7] != 32'sd2) begin
            $display("FC mode 00 mismatch: got=%0d", dut.class_logits[7]);
            errors = errors + 1;
        end

        @(posedge clk);
        @(negedge clk);
        precision_mode = 2'b01;
        start = 1;
        @(negedge clk);
        start = 0;
        wait (done);
        if (dut.class_logits[7] != 32'sd1) begin
            $display("FC mode 01 mismatch: got=%0d", dut.class_logits[7]);
            errors = errors + 1;
        end

        @(posedge clk);
        @(negedge clk);
        precision_mode = 2'b10;
        start = 1;
        @(negedge clk);
        start = 0;
        wait (done);
        if (dut.class_logits[7] != 32'sd0) begin
            $display("FC mode 10 mismatch: got=%0d", dut.class_logits[7]);
            errors = errors + 1;
        end

        @(posedge clk);
        @(negedge clk);
        precision_mode = 2'b11;
        start = 1;
        @(negedge clk);
        start = 0;
        wait (done);
        if (dut.class_logits[7] != 32'sd0) begin
            $display("FC mode 11 mismatch: got=%0d", dut.class_logits[7]);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("AI FULLY CONNECTED TEST PASSED");
        else
            $display("AI FULLY CONNECTED TEST FAILED");
        $finish;
    end

    initial begin
        #1000000;
        $display("TIMEOUT: AI fully connected");
        $finish;
    end
endmodule
