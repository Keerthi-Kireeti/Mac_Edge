`timescale 1ns/1ps

module tb_ai_conv_layer;
    reg clk;
    reg reset;
    reg start;
    reg [1:0] precision_mode;
    reg [71:0] pixel_window;
    reg [7:0] input_zero_point;
    reg [7:0] conv_zero_point;
    reg [575:0] conv_weights;
    reg [255:0] conv_bias;
    reg [255:0] multipliers;
    reg [7:0] trained_weights [0:71];
    reg [31:0] trained_bias [0:7];
    reg [31:0] trained_multipliers [0:7];
    reg [7:0] trained_window [0:8];
    reg [7:0] trained_expected [0:7];
    reg signed [8:0] mac_activation;
    reg signed [7:0] mac_weight;
    reg signed [31:0] mac_accumulator;
    reg [1:0] mac_precision_mode;
    wire signed [31:0] mac_result;
    wire conv_valid;
    wire signed [31:0] c0,c1,c2,c3,c4,c5,c6,c7;
    wire done;
    integer i;
    integer errors;

    always #5 clk = ~clk;

    AI_APPROX_MAC mac_reference (
        .activation(mac_activation),
        .weight(mac_weight),
        .accumulator(mac_accumulator),
        .precision_mode(mac_precision_mode),
        .mac_result(mac_result)
    );

    AI_CONV_LAYER dut (
        .clk(clk), .reset(reset), .start(start),
        .precision_mode(precision_mode),
        .pixel_window(pixel_window),
        .input_zero_point(input_zero_point),
        .conv_zero_point(conv_zero_point),
        .conv_weights_flat(conv_weights),
        .conv_bias_flat(conv_bias),
        .conv_requant_multipliers(multipliers),
        .conv_valid(conv_valid),
        .channel0(c0), .channel1(c1), .channel2(c2), .channel3(c3),
        .channel4(c4), .channel5(c5), .channel6(c6), .channel7(c7),
        .conv_done(done)
    );

    task start_conv;
        begin
            start = 1;
            @(negedge clk);
            start = 0;
            wait (done);
        end
    endtask

    task check_trained_channel;
        input integer channel;
        reg [31:0] actual;
        begin
            case (channel)
                0: actual = c0;
                1: actual = c1;
                2: actual = c2;
                3: actual = c3;
                4: actual = c4;
                5: actual = c5;
                6: actual = c6;
                7: actual = c7;
                default: actual = 32'hxxxxxxxx;
            endcase
            if (actual !== {24'd0, trained_expected[channel]}) begin
                $display("TRAINED CONV MISMATCH channel=%0d rtl=%0d ref=%0d",
                         channel, actual, trained_expected[channel]);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        precision_mode = 0;
        pixel_window = 0;
        input_zero_point = 0;
        conv_zero_point = 0;
        conv_weights = 0;
        conv_bias = 0;
        multipliers = 0;
        errors = 0;
        mac_activation = -9'sd255;
        mac_weight = 8'sd127;
        mac_accumulator = 32'sd10;
        mac_precision_mode = 2'b00;
        #1;
        if (mac_result != -32'sd32375)
            errors = errors + 1;
        mac_precision_mode = 2'b01;
        #1;
        if (mac_result != -32'sd32376)
            errors = errors + 1;
        mac_precision_mode = 2'b10;
        #1;
        if (mac_result != -32'sd32378)
            errors = errors + 1;
        mac_precision_mode = 2'b11;
        #1;
        if (mac_result != -32'sd32382)
            errors = errors + 1;

        $readmemh("model/weights/conv_weights.mem", trained_weights);
        $readmemh("model/weights/conv_bias.mem", trained_bias);
        $readmemh("model/weights/conv_requant.mem", trained_multipliers);
        $readmemh("model/quantized/golden0_window.mem", trained_window);
        $readmemh("model/quantized/golden0_conv.mem", trained_expected);
        for (i = 0; i < 72; i = i + 1)
            conv_weights[i*8 +: 8] = trained_weights[i];
        for (i = 0; i < 9; i = i + 1)
            pixel_window[i*8 +: 8] = trained_window[i];
        for (i = 0; i < 8; i = i + 1) begin
            conv_bias[i*32 +: 32] = trained_bias[i];
            multipliers[i*32 +: 32] = trained_multipliers[i];
        end

        repeat (3) @(negedge clk);
        reset = 0;
        start_conv();
        for (i = 0; i < 8; i = i + 1)
            check_trained_channel(i);

        // Exercise positive/negative weights, UINT8 maximum, zero input, and
        // a negative centered input with a nonzero input zero point.
        @(negedge clk);
        @(negedge clk);
        conv_weights = 0;
        conv_bias = 0;
        multipliers = {8{32'd1073741824}}; // Q31 value 0.5
        input_zero_point = 0;
        for (i = 0; i < 9; i = i + 1) begin
            conv_weights[i*8 +: 8] = 8'd2;
            conv_weights[(9+i)*8 +: 8] = -8'sd2;
            conv_weights[(18+i)*8 +: 8] = 8'd127;
        end
        pixel_window = 72'h010101010101010101;
        start_conv();
        if (c0 != 32'd9 || c1 != 0 || c2 != 32'd255)
            errors = errors + 1;

        @(negedge clk);
        @(negedge clk);
        pixel_window = {9{8'hff}};
        start_conv();
        if (c0 != 32'd255 || c1 != 0 || c2 != 32'd255)
            errors = errors + 1;

        @(negedge clk);
        @(negedge clk);
        pixel_window = 0;
        input_zero_point = 8'd127;
        start_conv();
        if (c0 != 0 || c1 != 32'd255 || c2 != 0)
            errors = errors + 1;

        @(negedge clk);
        @(negedge clk);
        conv_weights = 0;
        conv_bias = 0;
        multipliers = {8{32'd1073741824}};
        input_zero_point = 0;
        pixel_window = 72'h010101010101010101;
        for (i = 0; i < 9; i = i + 1)
            conv_weights[i*8 +: 8] = 8'd3;

        precision_mode = 2'b00;
        start_conv();
        if (c0 != 32'd14)
            errors = errors + 1;
        @(negedge clk);
        @(negedge clk);
        precision_mode = 2'b01;
        start_conv();
        if (c0 != 32'd9)
            errors = errors + 1;
        @(negedge clk);
        @(negedge clk);
        precision_mode = 2'b10;
        start_conv();
        if (c0 != 0)
            errors = errors + 1;
        @(negedge clk);
        @(negedge clk);
        precision_mode = 2'b11;
        start_conv();
        if (c0 != 0)
            errors = errors + 1;

        if (errors == 0)
            $display("AI CONV LAYER TEST PASSED");
        else
            $display("AI CONV LAYER TEST FAILED: errors=%0d", errors);
        $finish;
    end

    initial begin
        #100000;
        $display("TIMEOUT: AI conv layer");
        $finish;
    end
endmodule
