// ===== rtl/ai_activation.v =====

module AI_ACTIVATION (
    input wire signed [31:0] input_value,
    input wire [1:0] activation_mode,
    input wire signed [31:0] activation_zero_point,
    output wire signed [31:0] output_value
);
    assign output_value =
        (activation_mode == 2'b01 && input_value < activation_zero_point)
        ? activation_zero_point : input_value;
endmodule

// ===== rtl/ai_approx_mac.v =====

module AI_APPROX_MAC (
    input wire signed [8:0] activation,
    input wire signed [7:0] weight,
    input wire signed [31:0] accumulator,
    input wire [1:0] precision_mode,
    output wire signed [31:0] mac_result
);
    wire signed [16:0] exact_product;
    reg signed [16:0] approximate_product;

    assign exact_product = activation * weight;

    always @* begin
        case (precision_mode)
            2'b00: approximate_product = exact_product;
            2'b01: approximate_product = exact_product & 17'h1fffe;
            2'b10: approximate_product = exact_product & 17'h1fffc;
            2'b11: approximate_product = exact_product & 17'h1fff8;
            default: approximate_product = exact_product;
        endcase
    end

    assign mac_result = accumulator +
        {{15{approximate_product[16]}}, approximate_product};
endmodule

// ===== rtl/ai_conv_layer.v =====

module AI_CONV_LAYER (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [1:0] precision_mode,
    input wire [71:0] pixel_window,
    input wire [7:0] input_zero_point,
    input wire [7:0] conv_zero_point,
    input wire [575:0] conv_weights_flat,
    input wire [255:0] conv_bias_flat,
    input wire [255:0] conv_requant_multipliers,
    output reg conv_valid,
    output reg signed [31:0] channel0,
    output reg signed [31:0] channel1,
    output reg signed [31:0] channel2,
    output reg signed [31:0] channel3,
    output reg signed [31:0] channel4,
    output reg signed [31:0] channel5,
    output reg signed [31:0] channel6,
    output reg signed [31:0] channel7,
    output wire conv_done
);
    reg [3:0] state;
    reg [3:0] channel_index;
    reg [3:0] term_index;
    reg signed [31:0] accumulator;

    wire signed [31:0] activation_value;
    wire signed [31:0] requant_value;
    wire signed [31:0] channel_multiplier;
    wire [7:0] pixel;
    wire signed [8:0] centered_pixel;
    wire signed [7:0] weight;
    wire signed [31:0] mac_accumulator_next;

    assign conv_done = (state == 4'd5);
    assign pixel = pixel_window[term_index*8 +: 8];
    assign centered_pixel = $signed({1'b0, pixel}) -
                            $signed({1'b0, input_zero_point});
    assign weight = $signed(conv_weights_flat[
        (channel_index*9 + term_index)*8 +: 8
    ]);
    assign channel_multiplier = $signed(
        conv_requant_multipliers[channel_index*32 +: 32]
    );

    AI_APPROX_MAC mac_inst (
        .activation(centered_pixel),
        .weight(weight),
        .accumulator(accumulator),
        .precision_mode(precision_mode),
        .mac_result(mac_accumulator_next)
    );

    AI_ACTIVATION activation_inst (
        .input_value(requant_value),
        .activation_mode(2'b01),
        .activation_zero_point({24'd0, conv_zero_point}),
        .output_value(activation_value)
    );

    AI_REQUANTIZATION requant_inst (
        .accum(accumulator),
        .multiplier_q31(channel_multiplier),
        .zero_point({24'd0, conv_zero_point}),
        .saturate_mode(2'b11),
        .result(requant_value)
    );

    always @(posedge clk) begin
        if (reset) begin
            state <= 0;
            channel_index <= 0;
            term_index <= 0;
            accumulator <= 0;
            conv_valid <= 0;
            channel0 <= 0;
            channel1 <= 0;
            channel2 <= 0;
            channel3 <= 0;
            channel4 <= 0;
            channel5 <= 0;
            channel6 <= 0;
            channel7 <= 0;
        end else begin
            conv_valid <= 0;
            case (state)
                0: begin
                    if (start) begin
                        channel_index <= 0;
                        term_index <= 0;
                        accumulator <= $signed(conv_bias_flat[31:0]);
                        state <= 1;
                    end
                end
                1: begin
                    accumulator <= mac_accumulator_next;
                    if (term_index == 8) begin
                        state <= 2;
                    end else begin
                        term_index <= term_index + 1;
                    end
                end
                2: begin
                    case (channel_index)
                        0: channel0 <= activation_value;
                        1: channel1 <= activation_value;
                        2: channel2 <= activation_value;
                        3: channel3 <= activation_value;
                        4: channel4 <= activation_value;
                        5: channel5 <= activation_value;
                        6: channel6 <= activation_value;
                        7: channel7 <= activation_value;
                    endcase
                    if (channel_index == 7) begin
                        conv_valid <= 1;
                        state <= 5;
                    end else begin
                        channel_index <= channel_index + 1;
                        term_index <= 0;
                        accumulator <= $signed(conv_bias_flat[
                            (channel_index + 1)*32 +: 32
                        ]);
                        state <= 1;
                    end
                end
                5: begin
                    // One-cycle done pulse. The caller can sample the result
                    // and issue the next start without a level-sensitive
                    // handshake race.
                    state <= 0;
                end
                default: state <= 0;
            endcase
        end
    end
endmodule

// ===== rtl/ai_fully_connected.v =====

module AI_FULLY_CONNECTED #(
    parameter SYNC_WEIGHT_ROM = 0,
    parameter SYNC_FEATURE_ROM = 0
) (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [1:0] precision_mode,
    input wire [7:0] feature_data,
    input wire [7:0] weight_data,
    input wire [31:0] bias_data,
    input wire [319:0] requant_multipliers_flat,
    input wire [7:0] input_zero_point,
    input wire [31:0] zero_point,
    output wire [13:0] weight_address,
    output wire [3:0] bias_address,
    output wire [10:0] feature_address,
    output reg signed [31:0] logits,
    output reg [3:0] predicted_class,
    output wire done
);
    reg [3:0] state;
    reg [3:0] class_index;
    reg [10:0] feature_index;
    reg signed [31:0] accumulator;
    reg signed [31:0] class_logits [0:9];
    reg signed [31:0] max_logit;
    integer k;
    integer c;
    reg signed [31:0] temp_max;
    reg [3:0] temp_class;

    wire [7:0] feature_value;
    wire signed [8:0] centered_feature;
    wire signed [7:0] weight_value;
    wire signed [31:0] bias_value;
    wire signed [31:0] requant_multiplier;
    wire signed [31:0] requant_value;
    wire signed [31:0] mac_accumulator_next;

    assign done = (state == 4'd4);
    assign feature_value = feature_data;
    assign centered_feature = $signed({1'b0, feature_value}) -
                              $signed({1'b0, input_zero_point});
    assign weight_value = $signed(weight_data);
    assign bias_value = $signed(bias_data);
    assign weight_address =
        (SYNC_WEIGHT_ROM && state == 4'd1 && feature_index < 1351)
        ? class_index * 14'd1352 + feature_index + 1'b1 :
        (SYNC_WEIGHT_ROM && state == 4'd2 && class_index < 9)
        ? (class_index + 1'b1) * 14'd1352 :
        class_index * 14'd1352 + feature_index;
    assign bias_address = (state == 4'd2 && class_index < 9)
                        ? class_index + 1'b1 : class_index;
    assign feature_address =
        (SYNC_FEATURE_ROM && state == 4'd1 && feature_index < 1351)
        ? feature_index + 1'b1 :
        (SYNC_FEATURE_ROM && state == 4'd2) ? 11'd0 : feature_index;
    assign requant_multiplier = $signed(requant_multipliers_flat[
        class_index*32 +: 32
    ]);
    AI_APPROX_MAC mac_inst (
        .activation(centered_feature),
        .weight(weight_value),
        .accumulator(accumulator),
        .precision_mode(precision_mode),
        .mac_result(mac_accumulator_next)
    );

    AI_REQUANTIZATION fc_requant_inst (
        .accum(accumulator),
        .multiplier_q31(requant_multiplier),
        .zero_point(zero_point),
        .saturate_mode(2'b11),
        .result(requant_value)
    );

    always @(posedge clk) begin
        if (reset) begin
            state <= 0;
            class_index <= 0;
            feature_index <= 0;
            accumulator <= 0;
            logits <= 0;
            predicted_class <= 0;
            max_logit <= -32'sd2147483648;
            for (k = 0; k < 10; k = k + 1)
                class_logits[k] <= 0;
        end else begin
            case (state)
                0: begin
                    if (start) begin
                        class_index <= 0;
                        feature_index <= 0;
                        accumulator <= $signed(bias_value);
                        state <= (SYNC_WEIGHT_ROM || SYNC_FEATURE_ROM) ? 5 : 1;
                    end
                end
                1: begin
                    accumulator <= mac_accumulator_next;
                    if (feature_index == 1351) begin
                        state <= 2;
                    end else begin
                        feature_index <= feature_index + 1;
                    end
                end
                5: begin
                    state <= 1;
                end
                2: begin
                    logits <= requant_value;
                    class_logits[class_index] <= requant_value;
                    if (class_index == 9) begin
                        state <= 3;
                    end else begin
                        class_index <= class_index + 1;
                        feature_index <= 0;
                        accumulator <= bias_value;
                        state <= 1;
                    end
                end
                3: begin
                    temp_max = -32'sd2147483648;
                    temp_class = 0;
                    for (c = 0; c < 10; c = c + 1) begin
                        if (class_logits[c] > temp_max) begin
                            temp_max = class_logits[c];
                            temp_class = c[3:0];
                        end
                    end
                    max_logit <= temp_max;
                    predicted_class <= temp_class;
                    state <= 4;
                end
                4: begin
                    if (!start)
                        state <= 0;
                end
                default: state <= 0;
            endcase
        end
    end
endmodule

// ===== rtl/ai_inference_controller.v =====

module AI_INFERENCE_CONTROLLER (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [7:0] input_data,
    input wire input_valid,
    input wire [1:0] precision_mode,
    output wire input_ready,
    input wire [7:0] input_zero_point,
    input wire [7:0] conv_zero_point,
    input wire [575:0] conv_weights_flat,
    input wire [255:0] conv_bias_flat,
    input wire [255:0] conv_requant_multipliers,
    input wire [7:0] fc_weight_data,
    input wire [31:0] fc_bias_data,
    input wire [319:0] fc_requant_multipliers,
    input wire [31:0] fc_zero_point,
    output wire [13:0] fc_weight_address,
    output wire [3:0] fc_bias_address,
    output reg [3:0] predicted_class,
    output wire done
);
    reg [3:0] state;
    reg [9:0] image_count;
    reg [7:0] image_mem [0:783];
    reg [4:0] pool_y;
    reg [3:0] pool_x;
    reg [1:0] window_corner;
    reg [3:0] window_term;
    reg [1:0] window_row;
    reg [1:0] window_column;
    reg [71:0] conv_window;
    reg conv_start;
    reg fc_start;
    reg [1:0] inference_precision_mode;
    reg [7:0] conv_v1 [0:7];
    reg [7:0] conv_v2 [0:7];
    reg [7:0] conv_v3 [0:7];
    reg [7:0] conv_v4 [0:7];
    reg [7:0] pooled_mem [0:1351];
    reg [2:0] pool_channel;
    integer i;

    wire conv_valid;
    wire conv_done;
    wire signed [31:0] c0,c1,c2,c3,c4,c5,c6,c7;
    wire fc_done;
    wire signed [31:0] fc_logits;
    wire [3:0] fc_class;
    reg [7:0] pooled_feature_data;
    wire [10:0] fc_feature_address;
    wire [4:0] base_y;
    wire [4:0] base_x;
    wire [9:0] image_read_address;
    reg [7:0] image_read_data;
    reg image_read_pending;
    wire signed [31:0] pooled_channel_value;

    assign input_ready = (image_count < 10'd784);
    assign done = (state == 4'd15);
    assign base_y = {pool_y, 1'b0} + window_corner[1];
    assign base_x = {1'b0, pool_x, 1'b0} + window_corner[0];
    assign image_read_address =
        (base_y + window_row) * 10'd28 +
        (base_x + window_column);

    always @(posedge clk)
        if ((state == 1 || state == 3 || state == 5 || state == 7) &&
            !image_read_pending)
            image_read_data <= image_mem[image_read_address];

    AI_POOLING pool_inst (
        .value0({24'd0, conv_v1[pool_channel]}),
        .value1({24'd0, conv_v2[pool_channel]}),
        .value2({24'd0, conv_v3[pool_channel]}),
        .value3({24'd0, conv_v4[pool_channel]}),
        .pooled_value(pooled_channel_value)
    );


    always @(posedge clk)
        pooled_feature_data <= pooled_mem[fc_feature_address];

    AI_CONV_LAYER conv_inst (
        .clk(clk),
        .reset(reset),
        .start(conv_start),
        .precision_mode(inference_precision_mode),
        .pixel_window(conv_window),
        .input_zero_point(input_zero_point),
        .conv_zero_point(conv_zero_point),
        .conv_weights_flat(conv_weights_flat),
        .conv_bias_flat(conv_bias_flat),
        .conv_requant_multipliers(conv_requant_multipliers),
        .conv_valid(conv_valid),
        .channel0(c0), .channel1(c1), .channel2(c2), .channel3(c3),
        .channel4(c4), .channel5(c5), .channel6(c6), .channel7(c7),
        .conv_done(conv_done)
    );

    AI_FULLY_CONNECTED #(
        .SYNC_WEIGHT_ROM(1),
        .SYNC_FEATURE_ROM(1)
    ) fc_inst (
        .clk(clk),
        .reset(reset),
        .start(fc_start),
        .precision_mode(inference_precision_mode),
        .feature_data(pooled_feature_data),
        .weight_data(fc_weight_data),
        .bias_data(fc_bias_data),
        .requant_multipliers_flat(fc_requant_multipliers),
        .input_zero_point(conv_zero_point),
        .zero_point(fc_zero_point),
        .weight_address(fc_weight_address),
        .bias_address(fc_bias_address),
        .feature_address(fc_feature_address),
        .logits(fc_logits),
        .predicted_class(fc_class),
        .done(fc_done)
    );

    always @(posedge clk) begin
        if (reset) begin
            state <= 0;
            image_count <= 0;
            pool_y <= 0;
            pool_x <= 0;
            window_corner <= 0;
            window_term <= 0;
            window_row <= 0;
            window_column <= 0;
            pool_channel <= 0;
            conv_window <= 0;
            conv_start <= 0;
            fc_start <= 0;
            image_read_pending <= 0;
            inference_precision_mode <= 0;
            predicted_class <= 0;
        end else begin
            conv_start <= 0;
            fc_start <= 0;

            if (input_valid && input_ready) begin
                image_mem[image_count] <= input_data;
                image_count <= image_count + 1'b1;
            end

            case (state)
                0: begin
                    if (start && image_count == 10'd784) begin
                        inference_precision_mode <= precision_mode;
                        pool_y <= 0;
                        pool_x <= 0;
                        window_corner <= 0;
                        window_term <= 0;
                        window_row <= 0;
                        window_column <= 0;
                        state <= 1;
                    end
                end
                1, 3, 5, 7: begin
                    if (!image_read_pending) begin
                        image_read_pending <= 1;
                    end else begin
                        case (window_term)
                            0: conv_window[7:0] <= image_read_data;
                            1: conv_window[15:8] <= image_read_data;
                            2: conv_window[23:16] <= image_read_data;
                            3: conv_window[31:24] <= image_read_data;
                            4: conv_window[39:32] <= image_read_data;
                            5: conv_window[47:40] <= image_read_data;
                            6: conv_window[55:48] <= image_read_data;
                            7: conv_window[63:56] <= image_read_data;
                            8: conv_window[71:64] <= image_read_data;
                            default: begin end
                        endcase
                        image_read_pending <= 0;
                        if (window_term == 8) begin
                            conv_start <= 1;
                            window_term <= 0;
                            window_row <= 0;
                            window_column <= 0;
                            state <= state + 1'b1;
                        end else begin
                            window_term <= window_term + 1'b1;
                            if (window_column == 2) begin
                                window_column <= 0;
                                window_row <= window_row + 1'b1;
                            end else begin
                                window_column <= window_column + 1'b1;
                            end
                        end
                    end
                end
                2: begin
                    if (conv_done) begin
                        conv_v1[0] <= c0[7:0]; conv_v1[1] <= c1[7:0];
                        conv_v1[2] <= c2[7:0]; conv_v1[3] <= c3[7:0];
                        conv_v1[4] <= c4[7:0]; conv_v1[5] <= c5[7:0];
                        conv_v1[6] <= c6[7:0]; conv_v1[7] <= c7[7:0];
                        window_corner <= 1;
                        window_term <= 0;
                        state <= 3;
                    end
                end
                4: begin
                    if (conv_done) begin
                        conv_v2[0] <= c0[7:0]; conv_v2[1] <= c1[7:0];
                        conv_v2[2] <= c2[7:0]; conv_v2[3] <= c3[7:0];
                        conv_v2[4] <= c4[7:0]; conv_v2[5] <= c5[7:0];
                        conv_v2[6] <= c6[7:0]; conv_v2[7] <= c7[7:0];
                        window_corner <= 2;
                        window_term <= 0;
                        state <= 5;
                    end
                end
                6: begin
                    if (conv_done) begin
                        conv_v3[0] <= c0[7:0]; conv_v3[1] <= c1[7:0];
                        conv_v3[2] <= c2[7:0]; conv_v3[3] <= c3[7:0];
                        conv_v3[4] <= c4[7:0]; conv_v3[5] <= c5[7:0];
                        conv_v3[6] <= c6[7:0]; conv_v3[7] <= c7[7:0];
                        window_corner <= 3;
                        window_term <= 0;
                        state <= 7;
                    end
                end
                8: begin
                    if (conv_done) begin
                        conv_v4[0] <= c0[7:0]; conv_v4[1] <= c1[7:0];
                        conv_v4[2] <= c2[7:0]; conv_v4[3] <= c3[7:0];
                        conv_v4[4] <= c4[7:0]; conv_v4[5] <= c5[7:0];
                        conv_v4[6] <= c6[7:0]; conv_v4[7] <= c7[7:0];
                        state <= 9;
                    end
                end
                9: begin
                    pool_channel <= 0;
                    state <= 12;
                end
                12: begin
                    pooled_mem[pool_channel*169 + pool_y*13 + pool_x] <=
                        pooled_channel_value[7:0];
                    if (pool_channel == 7) begin
                        window_corner <= 0;
                        if (pool_x == 12) begin
                            pool_x <= 0;
                            if (pool_y == 12) begin
                                state <= 10;
                            end else begin
                                pool_y <= pool_y + 1'b1;
                                window_term <= 0;
                                state <= 1;
                            end
                        end else begin
                            pool_x <= pool_x + 1'b1;
                            window_term <= 0;
                            state <= 1;
                        end
                    end else begin
                        pool_channel <= pool_channel + 1'b1;
                    end
                end
                10: begin
                    fc_start <= 1;
                    state <= 11;
                end
                11: begin
                    if (fc_done) begin
                        predicted_class <= fc_class;
                        state <= 15;
                    end
                end
                15: begin
                    if (!start)
                        state <= 0;
                end
                default: state <= 0;
            endcase
        end
    end
endmodule

// ===== rtl/ai_pooling.v =====

module AI_POOLING (
    input wire signed [31:0] value0,
    input wire signed [31:0] value1,
    input wire signed [31:0] value2,
    input wire signed [31:0] value3,
    output wire signed [31:0] pooled_value
);
    wire signed [31:0] max01;
    wire signed [31:0] max23;
    assign max01 = (value0 > value1) ? value0 : value1;
    assign max23 = (value2 > value3) ? value2 : value3;
    assign pooled_value = (max01 > max23) ? max01 : max23;
endmodule

// ===== rtl/ai_requantization.v =====

module AI_REQUANTIZATION (
    input wire signed [31:0] accum,
    input wire signed [31:0] multiplier_q31,
    input wire signed [31:0] zero_point,
    input wire [1:0] saturate_mode,
    output reg signed [31:0] result
);
    reg signed [63:0] scaled;
    reg signed [63:0] rounded;

    always @* begin
        scaled = accum * multiplier_q31;
        // Q31 round-to-nearest with ties toward +infinity. Keep this exact
        // rule in the software golden reference as well.
        rounded = (scaled + 64'sd1073741824) >>> 31;
        rounded = rounded + zero_point;

        if (saturate_mode == 2'b01) begin
            if (rounded > 64'sd127)
                rounded = 64'sd127;
            else if (rounded < -64'sd128)
                rounded = -64'sd128;
        end else if (saturate_mode == 2'b10) begin
            if (rounded > 64'sd2147483647)
                rounded = 64'sd2147483647;
            else if (rounded < -64'sd2147483648)
                rounded = -64'sd2147483648;
        end else if (saturate_mode == 2'b11) begin
            if (rounded > 64'sd255)
                rounded = 64'sd255;
            else if (rounded < 0)
                rounded = 0;
        end

        result = rounded[31:0];
    end
endmodule

// ===== rtl/conv3x3_engine.v =====


module CONV3X3_ENGINE (
    input wire clk,
    input wire reset,
    input wire start,

    input wire [71:0] pixel_window,
    input wire [71:0] weight_kernel,

    input wire [1:0] mode,

    output wire signed [31:0] conv_result,
    output wire done
);

    reg [1:0] state;
    reg [3:0] index;

    localparam IDLE  = 2'b00;
    localparam CLEAR = 2'b01;
    localparam RUN   = 2'b10;
    localparam DONE  = 2'b11;

    wire signed [7:0] selected_pixel;
    wire signed [7:0] selected_weight;

    wire signed [31:0] accumulator_result;

    assign selected_pixel =
        pixel_window[index * 8 +: 8];

    assign selected_weight =
        weight_kernel[index * 8 +: 8];

    wire clear_accumulator = (state == CLEAR);
    wire accumulate = (state == RUN);

    APPROX_MAC_ACCUMULATOR accumulator_inst (
        .clk(clk),
        .reset(reset),
        .clear(clear_accumulator),
        .accumulate(accumulate),
        .x(selected_pixel),
        .w(selected_weight),
        .mode(mode),
        .accumulator(accumulator_result)
    );

    // ReLU activation
    assign conv_result =
        (accumulator_result < 0)
        ? 32'sd0
        : accumulator_result;

    assign done = (state == DONE);

    always @(posedge clk) begin

        if (reset) begin
            state <= IDLE;
            index <= 0;
        end

        else begin

            case (state)

                IDLE: begin
                    if (start) begin
                        index <= 0;
                        state <= CLEAR;
                    end
                end

                CLEAR: begin
                    index <= 0;
                    state <= RUN;
                end

                RUN: begin
                    if (index == 8) begin
                        state <= DONE;
                    end
                    else begin
                        index <= index + 1'b1;
                    end
                end

                DONE: begin
                    if (start) begin
                        index <= 0;
                        state <= CLEAR;
                    end
                end

                default: begin
                    state <= IDLE;
                    index <= 0;
                end

            endcase

        end
    end

endmodule

// ===== rtl/feature_comb_top.v =====

module FEATURE_COMB_TOP (
    input wire [1567:0] map1,
    input wire [1567:0] map2,

    output wire signed [37:0] sum1,
    output wire signed [37:0] sum2,

    output wire signed [31:0] max1,
    output wire signed [31:0] max2,

    output wire signed [31:0] min1,
    output wire signed [31:0] min2,

    output wire signed [31:0] avg1,
    output wire signed [31:0] avg2
);

    FEATURE_EXTRACTION dut (
        .pooled_map1_flat(map1),
        .pooled_map2_flat(map2),
        .sum1(sum1),
        .sum2(sum2),
        .max1(max1),
        .max2(max2),
        .min1(min1),
        .min2(min2),
        .average1(avg1),
        .average2(avg2)
    );

endmodule

// Define MAC_EDGEAI_USE_ORIGINAL_SEQ to select the original divider implementation; iterative is the default.

`ifdef MAC_EDGEAI_USE_ORIGINAL_SEQ


module FEATURE_EXTRACTION_SEQ (

    input wire clk,
    input wire reset,
    input wire start,

    input wire [1567:0] pooled_map1_flat,
    input wire [1567:0] pooled_map2_flat,

    output reg signed [37:0] sum1,
    output reg signed [37:0] sum2,

    output reg signed [31:0] max1,
    output reg signed [31:0] max2,

    output reg signed [31:0] min1,
    output reg signed [31:0] min2,

    output reg signed [31:0] average1,
    output reg signed [31:0] average2,

    output wire done

);

    // FSM states
    localparam IDLE         = 3'd0;
    localparam PROCESS_MAP1 = 3'd1;
    localparam LOAD_MAP2    = 3'd2;
    localparam PROCESS_MAP2 = 3'd3;
    localparam FINISH       = 3'd4;

    reg [2:0] state;

    // Position within the 7x7 feature map
    reg [5:0] index;

    // Shared arithmetic registers
    reg signed [37:0] sum_accumulator;

    reg signed [31:0] running_max;
    reg signed [31:0] running_min;

    // Selected input value
    wire signed [31:0] current_value;

    assign current_value =
        (state == PROCESS_MAP2)
        ? $signed(pooled_map2_flat[index*32 +: 32])
        : $signed(pooled_map1_flat[index*32 +: 32]);

    // Sign extension for 38-bit accumulation
    wire signed [37:0] extended_value;

    assign extended_value =
        {{6{current_value[31]}}, current_value};

    // Shared next-value calculations
    wire signed [37:0] next_sum;

    wire signed [31:0] next_max;
    wire signed [31:0] next_min;

    assign next_sum = sum_accumulator + extended_value;

    assign next_max =
        (current_value > running_max)
        ? current_value : running_max;

    assign next_min =
        (current_value < running_min)
        ? current_value : running_min;

    assign done = (state == FINISH);

    always @(posedge clk) begin

        if (reset) begin

            state <= IDLE;
            index <= 0;

            sum_accumulator <= 0;

            running_max <= 0;
            running_min <= 0;

            sum1 <= 0;
            sum2 <= 0;

            max1 <= 0;
            max2 <= 0;

            min1 <= 0;
            min2 <= 0;

            average1 <= 0;
            average2 <= 0;

        end

        else begin

            case (state)

                IDLE: begin

                    if (start) begin

                        index <= 0;

                        sum_accumulator <= 0;

                        running_max <=
                            $signed(pooled_map1_flat[31:0]);

                        running_min <=
                            $signed(pooled_map1_flat[31:0]);

                        state <= PROCESS_MAP1;

                    end

                end

                PROCESS_MAP1: begin

                    // Process one Filter 1 value per cycle
                    sum_accumulator <= next_sum;

                    running_max <= next_max;
                    running_min <= next_min;

                    if (index == 48) begin

                        sum1 <= next_sum;
                        max1 <= next_max;
                        min1 <= next_min;

                        average1 <= next_sum / 49;

                        state <= LOAD_MAP2;

                    end

                    else begin

                        index <= index + 1'b1;

                    end

                end

                LOAD_MAP2: begin

                    // Reinitialize shared datapath
                    // for Filter 2

                    index <= 0;

                    sum_accumulator <= 0;

                    running_max <=
                        $signed(pooled_map2_flat[31:0]);

                    running_min <=
                        $signed(pooled_map2_flat[31:0]);

                    state <= PROCESS_MAP2;

                end

                PROCESS_MAP2: begin

                    // Process one Filter 2 value per cycle
                    sum_accumulator <= next_sum;

                    running_max <= next_max;
                    running_min <= next_min;

                    if (index == 48) begin

                        sum2 <= next_sum;
                        max2 <= next_max;
                        min2 <= next_min;

                        average2 <= next_sum / 49;

                        state <= FINISH;

                    end

                    else begin

                        index <= index + 1'b1;

                    end

                end

                FINISH: begin

                    // Wait until start is released
                    if (!start)
                        state <= IDLE;

                end

                default: begin

                    state <= IDLE;
                    index <= 0;

                end

            endcase

        end

    end

endmodule

`else

// Sequential feature extraction with a shared iterative divider by 49.
// The module interface is unchanged from the original FEATURE_EXTRACTION_SEQ.
// Division is exact signed integer division (truncation toward zero).
module FEATURE_EXTRACTION_SEQ (
    input wire clk,
    input wire reset,
    input wire start,

    input wire [1567:0] pooled_map1_flat,
    input wire [1567:0] pooled_map2_flat,

    output reg signed [37:0] sum1,
    output reg signed [37:0] sum2,

    output reg signed [31:0] max1,
    output reg signed [31:0] max2,

    output reg signed [31:0] min1,
    output reg signed [31:0] min2,

    output reg signed [31:0] average1,
    output reg signed [31:0] average2,

    output wire done
);

    localparam IDLE         = 3'd0;
    localparam PROCESS_MAP1 = 3'd1;
    localparam DIVIDE_MAP1  = 3'd2;
    localparam LOAD_MAP2    = 3'd3;
    localparam PROCESS_MAP2 = 3'd4;
    localparam DIVIDE_MAP2  = 3'd5;
    localparam FINISH       = 3'd6;

    reg [2:0] state;
    reg [5:0] index;

    // Shared accumulation and extrema datapath.
    reg signed [37:0] sum_accumulator;
    reg signed [31:0] running_max;
    reg signed [31:0] running_min;

    wire signed [31:0] current_value;
    assign current_value =
        (state == PROCESS_MAP2)
        ? $signed(pooled_map2_flat[index*32 +: 32])
        : $signed(pooled_map1_flat[index*32 +: 32]);

    wire signed [37:0] extended_value;
    assign extended_value = {{6{current_value[31]}}, current_value};

    wire signed [37:0] next_sum;
    wire signed [31:0] next_max;
    wire signed [31:0] next_min;

    assign next_sum = sum_accumulator + extended_value;
    assign next_max = (current_value > running_max) ? current_value : running_max;
    assign next_min = (current_value < running_min) ? current_value : running_min;

    // Shared 38-step restoring divider.
    // The magnitude is divided by 49; sign is applied to the quotient at the end.
    reg [37:0] dividend_shift;
    reg [31:0] quotient_reg;
    reg [5:0] remainder_reg;
    reg [5:0] divide_count;
    reg divider_negative;

    wire [6:0] shifted_remainder;
    wire quotient_bit;
    wire [6:0] remainder_subtracted;
    wire [5:0] remainder_next;
    wire [31:0] quotient_next;

    assign shifted_remainder = {remainder_reg, dividend_shift[37]};
    assign quotient_bit = (shifted_remainder >= 7'd49);
    assign remainder_subtracted = shifted_remainder - 7'd49;
    assign remainder_next =
        quotient_bit ? remainder_subtracted[5:0] : shifted_remainder[5:0];
    assign quotient_next = {quotient_reg[30:0], quotient_bit};

    assign done = (state == FINISH);

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            index <= 0;

            sum_accumulator <= 0;
            running_max <= 0;
            running_min <= 0;

            sum1 <= 0;
            sum2 <= 0;
            max1 <= 0;
            max2 <= 0;
            min1 <= 0;
            min2 <= 0;
            average1 <= 0;
            average2 <= 0;

            dividend_shift <= 0;
            quotient_reg <= 0;
            remainder_reg <= 0;
            divide_count <= 0;
            divider_negative <= 0;
        end else begin
            case (state)
                IDLE: begin
                    if (start) begin
                        index <= 0;
                        sum_accumulator <= 0;
                        running_max <= $signed(pooled_map1_flat[31:0]);
                        running_min <= $signed(pooled_map1_flat[31:0]);
                        state <= PROCESS_MAP1;
                    end
                end

                PROCESS_MAP1: begin
                    sum_accumulator <= next_sum;
                    running_max <= next_max;
                    running_min <= next_min;

                    if (index == 6'd48) begin
                        sum1 <= next_sum;
                        max1 <= next_max;
                        min1 <= next_min;

                        // Load absolute value of the completed signed sum.
                        dividend_shift <= next_sum[37] ? -next_sum : next_sum;
                        divider_negative <= next_sum[37];
                        quotient_reg <= 0;
                        remainder_reg <= 0;
                        divide_count <= 0;
                        state <= DIVIDE_MAP1;
                    end else begin
                        index <= index + 1'b1;
                    end
                end

                DIVIDE_MAP1: begin
                    dividend_shift <= {dividend_shift[36:0], 1'b0};
                    quotient_reg <= quotient_next;
                    remainder_reg <= remainder_next;

                    if (divide_count == 6'd37) begin
                        average1 <= divider_negative
                                  ? -$signed(quotient_next)
                                  :  $signed(quotient_next);
                        state <= LOAD_MAP2;
                    end else begin
                        divide_count <= divide_count + 1'b1;
                    end
                end

                LOAD_MAP2: begin
                    index <= 0;
                    sum_accumulator <= 0;
                    running_max <= $signed(pooled_map2_flat[31:0]);
                    running_min <= $signed(pooled_map2_flat[31:0]);
                    state <= PROCESS_MAP2;
                end

                PROCESS_MAP2: begin
                    sum_accumulator <= next_sum;
                    running_max <= next_max;
                    running_min <= next_min;

                    if (index == 6'd48) begin
                        sum2 <= next_sum;
                        max2 <= next_max;
                        min2 <= next_min;

                        dividend_shift <= next_sum[37] ? -next_sum : next_sum;
                        divider_negative <= next_sum[37];
                        quotient_reg <= 0;
                        remainder_reg <= 0;
                        divide_count <= 0;
                        state <= DIVIDE_MAP2;
                    end else begin
                        index <= index + 1'b1;
                    end
                end

                DIVIDE_MAP2: begin
                    dividend_shift <= {dividend_shift[36:0], 1'b0};
                    quotient_reg <= quotient_next;
                    remainder_reg <= remainder_next;

                    if (divide_count == 6'd37) begin
                        average2 <= divider_negative
                                  ? -$signed(quotient_next)
                                  :  $signed(quotient_next);
                        state <= FINISH;
                    end else begin
                        divide_count <= divide_count + 1'b1;
                    end
                end

                FINISH: begin
                    if (!start)
                        state <= IDLE;
                end

                default: begin
                    state <= IDLE;
                    index <= 0;
                end
            endcase
        end
    end

endmodule

`endif

// ===== rtl/feature_extraction_stream.v =====

// Streaming feature extraction for two 7x7 pooled feature maps.
// Feed exactly 49 signed 32-bit samples for map 1, then 49 for map 2.
// ITERATIVE_DIVIDER=0: combinational constant division by 49.
// ITERATIVE_DIVIDER=1: shared 38-cycle restoring divider by 49.
module FEATURE_EXTRACTION_STREAM #(
    parameter ITERATIVE_DIVIDER = 0
) (
    input wire clk,
    input wire reset,
    input wire start,

    input wire data_valid,
    input wire signed [31:0] data_in,
    output wire input_ready,

    output reg signed [37:0] sum1,
    output reg signed [37:0] sum2,

    output reg signed [31:0] max1,
    output reg signed [31:0] max2,

    output reg signed [31:0] min1,
    output reg signed [31:0] min2,

    output reg signed [31:0] average1,
    output reg signed [31:0] average2,

    output wire done
);

    localparam IDLE        = 3'd0;
    localparam COLLECT_MAP1= 3'd1;
    localparam DIVIDE_MAP1 = 3'd2;
    localparam COLLECT_MAP2= 3'd3;
    localparam DIVIDE_MAP2 = 3'd4;
    localparam FINISH      = 3'd5;

    reg [2:0] state;
    reg [5:0] index;

    reg signed [37:0] sum_accumulator;
    reg signed [31:0] running_max;
    reg signed [31:0] running_min;

    wire signed [37:0] extended_input;
    wire signed [37:0] sum_with_input;
    wire signed [31:0] max_with_input;
    wire signed [31:0] min_with_input;

    assign extended_input = {{6{data_in[31]}}, data_in};

    // The first accepted value initializes sum/max/min for each map.
    assign sum_with_input =
        (index == 6'd0) ? extended_input :
                          (sum_accumulator + extended_input);

    assign max_with_input =
        (index == 6'd0 || data_in > running_max) ? data_in : running_max;

    assign min_with_input =
        (index == 6'd0 || data_in < running_min) ? data_in : running_min;

    assign input_ready =
        (state == COLLECT_MAP1) || (state == COLLECT_MAP2);

    assign done = (state == FINISH);

    // Shared restoring divider registers. They are optimized away when
    // ITERATIVE_DIVIDER=0.
    reg [37:0] dividend_shift;
    reg [31:0] quotient_reg;
    reg [5:0] remainder_reg;
    reg [5:0] divide_count;
    reg divider_negative;

    wire [6:0] shifted_remainder;
    wire quotient_bit;
    wire [6:0] remainder_subtracted;
    wire [5:0] remainder_next;
    wire [31:0] quotient_next;

    assign shifted_remainder = {remainder_reg, dividend_shift[37]};
    assign quotient_bit = (shifted_remainder >= 7'd49);
    assign remainder_subtracted = shifted_remainder - 7'd49;
    assign remainder_next =
        quotient_bit ? remainder_subtracted[5:0] :
                       shifted_remainder[5:0];
    assign quotient_next = {quotient_reg[30:0], quotient_bit};

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            index <= 6'd0;

            sum_accumulator <= 38'sd0;
            running_max <= 32'sd0;
            running_min <= 32'sd0;

            sum1 <= 38'sd0;
            sum2 <= 38'sd0;
            max1 <= 32'sd0;
            max2 <= 32'sd0;
            min1 <= 32'sd0;
            min2 <= 32'sd0;
            average1 <= 32'sd0;
            average2 <= 32'sd0;

            dividend_shift <= 38'd0;
            quotient_reg <= 32'd0;
            remainder_reg <= 6'd0;
            divide_count <= 6'd0;
            divider_negative <= 1'b0;
        end else begin
            case (state)
                IDLE: begin
                    if (start) begin
                        index <= 6'd0;
                        sum_accumulator <= 38'sd0;
                        state <= COLLECT_MAP1;
                    end
                end

                COLLECT_MAP1: begin
                    if (data_valid) begin
                        sum_accumulator <= sum_with_input;
                        running_max <= max_with_input;
                        running_min <= min_with_input;

                        if (index == 6'd48) begin
                            sum1 <= sum_with_input;
                            max1 <= max_with_input;
                            min1 <= min_with_input;

                            if (ITERATIVE_DIVIDER != 0) begin
                                dividend_shift <= sum_with_input[37] ?
                                                  -sum_with_input :
                                                   sum_with_input;
                                divider_negative <= sum_with_input[37];
                                quotient_reg <= 32'd0;
                                remainder_reg <= 6'd0;
                                divide_count <= 6'd0;
                                state <= DIVIDE_MAP1;
                            end else begin
                                average1 <= sum_with_input / 49;
                                index <= 6'd0;
                                sum_accumulator <= 38'sd0;
                                state <= COLLECT_MAP2;
                            end
                        end else begin
                            index <= index + 1'b1;
                        end
                    end
                end

                DIVIDE_MAP1: begin
                    dividend_shift <= {dividend_shift[36:0], 1'b0};
                    quotient_reg <= quotient_next;
                    remainder_reg <= remainder_next;

                    if (divide_count == 6'd37) begin
                        average1 <= divider_negative ?
                                    -$signed(quotient_next) :
                                     $signed(quotient_next);
                        index <= 6'd0;
                        sum_accumulator <= 38'sd0;
                        state <= COLLECT_MAP2;
                    end else begin
                        divide_count <= divide_count + 1'b1;
                    end
                end

                COLLECT_MAP2: begin
                    if (data_valid) begin
                        sum_accumulator <= sum_with_input;
                        running_max <= max_with_input;
                        running_min <= min_with_input;

                        if (index == 6'd48) begin
                            sum2 <= sum_with_input;
                            max2 <= max_with_input;
                            min2 <= min_with_input;

                            if (ITERATIVE_DIVIDER != 0) begin
                                dividend_shift <= sum_with_input[37] ?
                                                  -sum_with_input :
                                                   sum_with_input;
                                divider_negative <= sum_with_input[37];
                                quotient_reg <= 32'd0;
                                remainder_reg <= 6'd0;
                                divide_count <= 6'd0;
                                state <= DIVIDE_MAP2;
                            end else begin
                                average2 <= sum_with_input / 49;
                                state <= FINISH;
                            end
                        end else begin
                            index <= index + 1'b1;
                        end
                    end
                end

                DIVIDE_MAP2: begin
                    dividend_shift <= {dividend_shift[36:0], 1'b0};
                    quotient_reg <= quotient_next;
                    remainder_reg <= remainder_next;

                    if (divide_count == 6'd37) begin
                        average2 <= divider_negative ?
                                    -$signed(quotient_next) :
                                     $signed(quotient_next);
                        state <= FINISH;
                    end else begin
                        divide_count <= divide_count + 1'b1;
                    end
                end

                // Hold done high until the next start pulse.
                FINISH: begin
                    if (start) begin
                        index <= 6'd0;
                        sum_accumulator <= 38'sd0;
                        state <= COLLECT_MAP1;
                    end
                end

                default: begin
                    state <= IDLE;
                    index <= 6'd0;
                end
            endcase
        end
    end

endmodule

// ===== rtl/feature_extraction.v =====


module FEATURE_EXTRACTION (

    input wire [1567:0] pooled_map1_flat,
    input wire [1567:0] pooled_map2_flat,

    output reg signed [37:0] sum1,
    output reg signed [37:0] sum2,

    output reg signed [31:0] max1,
    output reg signed [31:0] max2,

    output reg signed [31:0] min1,
    output reg signed [31:0] min2,

    output reg signed [31:0] average1,
    output reg signed [31:0] average2

);

    integer i;

    reg signed [31:0] value1;
    reg signed [31:0] value2;

    always @(*) begin

        // Initialize accumulators
        sum1 = 38'sd0;
        sum2 = 38'sd0;

        max1 = $signed(pooled_map1_flat[31:0]);
        max2 = $signed(pooled_map2_flat[31:0]);

        min1 = $signed(pooled_map1_flat[31:0]);
        min2 = $signed(pooled_map2_flat[31:0]);

        // Process all 49 values
        for (i = 0; i < 49; i = i + 1) begin

            value1 = $signed(
                pooled_map1_flat[i*32 +: 32]
            );

            value2 = $signed(
                pooled_map2_flat[i*32 +: 32]
            );

            // Sum
            sum1 = sum1 + value1;
            sum2 = sum2 + value2;

            // Maximum for Filter 1
            if (value1 > max1)
                max1 = value1;

            // Maximum for Filter 2
            if (value2 > max2)
                max2 = value2;

            // Minimum for Filter 1
            if (value1 < min1)
                min1 = value1;

            // Minimum for Filter 2
            if (value2 < min2)
                min2 = value2;

        end

        // Integer average
        average1 = sum1 / 49;
        average2 = sum2 / 49;

    end

endmodule

// ===== rtl/feature_seq_physical_top.v =====


module FEATURE_SEQ_PHYSICAL_TOP (
    input wire clk,
    input wire reset,
    input wire start,
    output wire done
);

    reg [1567:0] map1_bus;
    reg [1567:0] map2_bus;

    integer i;

    wire signed [37:0] sum1;
    wire signed [37:0] sum2;

    wire signed [31:0] max1;
    wire signed [31:0] max2;

    wire signed [31:0] min1;
    wire signed [31:0] min2;

    wire signed [31:0] avg1;
    wire signed [31:0] avg2;

    initial begin
        for (i = 0; i < 49; i = i + 1) begin
            map1_bus[i*32 +: 32] = i * 10;
            map2_bus[i*32 +: 32] = i * 20;
        end
    end

    FEATURE_SEQ_TOP dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .map1(map1_bus),
        .map2(map2_bus),
        .sum1(sum1),
        .sum2(sum2),
        .max1(max1),
        .max2(max2),
        .min1(min1),
        .min2(min2),
        .avg1(avg1),
        .avg2(avg2),
        .done(done)
    );

endmodule

// ===== rtl/feature_seq_runtime_top.v =====


module FEATURE_SEQ_RUNTIME_TOP (
    input wire clk,
    input wire reset,
    input wire start,

    input wire write_en,
    input wire write_map,
    input wire [5:0] write_addr,
    input wire signed [31:0] write_data,

    output wire done,
    output wire [31:0] result_digest
);

    reg [31:0] map1_mem [0:48];
    reg [31:0] map2_mem [0:48];

    reg [1567:0] map1_bus;
    reg [1567:0] map2_bus;

    integer j;

    wire signed [37:0] sum1;
    wire signed [37:0] sum2;

    wire signed [31:0] max1;
    wire signed [31:0] max2;

    wire signed [31:0] min1;
    wire signed [31:0] min2;

    wire signed [31:0] avg1;
    wire signed [31:0] avg2;

    always @(posedge clk) begin
        if (write_en && write_addr < 49) begin
            if (write_map == 1'b0)
                map1_mem[write_addr] <= write_data;
            else
                map2_mem[write_addr] <= write_data;
        end
    end

    always @(*) begin
        for (j = 0; j < 49; j = j + 1) begin
            map1_bus[j*32 +: 32] = map1_mem[j];
            map2_bus[j*32 +: 32] = map2_mem[j];
        end
    end

    FEATURE_SEQ_TOP dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .map1(map1_bus),
        .map2(map2_bus),
        .sum1(sum1),
        .sum2(sum2),
        .max1(max1),
        .max2(max2),
        .min1(min1),
        .min2(min2),
        .avg1(avg1),
        .avg2(avg2),
        .done(done)
    );

    assign result_digest =
        sum1[31:0] ^
        {26'b0, sum1[37:32]} ^
        sum2[31:0] ^
        {26'b0, sum2[37:32]} ^
        max1 ^ max2 ^
        min1 ^ min2 ^
        avg1 ^ avg2;

endmodule

// ===== rtl/feature_seq_top.v =====

module FEATURE_SEQ_TOP (
    input wire clk,
    input wire reset,
    input wire start,

    input wire [1567:0] map1,
    input wire [1567:0] map2,

    output wire signed [37:0] sum1,
    output wire signed [37:0] sum2,

    output wire signed [31:0] max1,
    output wire signed [31:0] max2,

    output wire signed [31:0] min1,
    output wire signed [31:0] min2,

    output wire signed [31:0] avg1,
    output wire signed [31:0] avg2,

    output wire done
);

    FEATURE_EXTRACTION_SEQ dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .pooled_map1_flat(map1),
        .pooled_map2_flat(map2),
        .sum1(sum1),
        .sum2(sum2),
        .max1(max1),
        .max2(max2),
        .min1(min1),
        .min2(min2),
        .average1(avg1),
        .average2(avg2),
        .done(done)
    );

endmodule

// ===== rtl/feature_stream_physical_top.v =====

// Small-pin-count wrapper for iCE40 placement/timing.
// The input stream is runtime-driven; no large feature-map buses or
// constant feature-map contents are present.
module FEATURE_STREAM_PHYSICAL_TOP #(
    parameter ITERATIVE_DIVIDER = 1
) (
    input wire clk,
    input wire reset,
    input wire start,
    input wire data_valid,
    input wire signed [31:0] data_in,

    output wire input_ready,
    output wire done,
    output wire [31:0] result_digest
);

    wire signed [37:0] sum1;
    wire signed [37:0] sum2;
    wire signed [31:0] max1;
    wire signed [31:0] max2;
    wire signed [31:0] min1;
    wire signed [31:0] min2;
    wire signed [31:0] average1;
    wire signed [31:0] average2;

    FEATURE_EXTRACTION_STREAM #(
        .ITERATIVE_DIVIDER(ITERATIVE_DIVIDER)
    ) dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .data_valid(data_valid),
        .data_in(data_in),
        .input_ready(input_ready),
        .sum1(sum1),
        .sum2(sum2),
        .max1(max1),
        .max2(max2),
        .min1(min1),
        .min2(min2),
        .average1(average1),
        .average2(average2),
        .done(done)
    );

    // All eight result values affect observable top-level outputs.
    assign result_digest =
        sum1[31:0] ^
        {{26{1'b0}}, sum1[37:32]} ^
        sum2[31:0] ^
        {{26{1'b0}}, sum2[37:32]} ^
        max1 ^ max2 ^
        min1 ^ min2 ^
        average1 ^ average2;

endmodule

// ===== rtl/full_edge_ai_stream_top.v =====

module FULL_EDGE_AI_STREAM_TOP (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [1:0] mode,
    input wire [71:0] filter1_kernel,
    input wire [71:0] filter2_kernel,

    output wire [7:0] windows_processed,
    output wire conv_done,
    output wire feature_done,
    output wire done,
    output wire input_ready,

    output wire [6271:0] feature_map1_flat,
    output wire [6271:0] feature_map2_flat,
    output wire [1567:0] pooled_map1_flat,
    output wire [1567:0] pooled_map2_flat,

    output wire signed [37:0] sum1,
    output wire signed [37:0] sum2,
    output wire signed [31:0] max1,
    output wire signed [31:0] max2,
    output wire signed [31:0] min1,
    output wire signed [31:0] min2,
    output wire signed [31:0] average1,
    output wire signed [31:0] average2
);

    localparam IDLE          = 3'd0;
    localparam START_CONV    = 3'd1;
    localparam WAIT_CONV     = 3'd2;
    localparam STREAM_MAP1   = 3'd3;
    localparam STREAM_MAP2   = 3'd4;
    localparam FINISH        = 3'd5;

    reg [2:0] state;
    reg [5:0] stream_index;
    reg conv_start;
    reg feature_start;
    wire feature_data_valid;

    TWO_FILTER_CONV_CONTROLLER conv_inst (
        .clk(clk),
        .reset(reset),
        .start(conv_start),
        .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .feature_map1_flat(feature_map1_flat),
        .feature_map2_flat(feature_map2_flat),
        .windows_processed(windows_processed),
        .done(conv_done)
    );

    TWO_FILTER_MAXPOOL pool_inst (
        .feature_map1_flat(feature_map1_flat),
        .feature_map2_flat(feature_map2_flat),
        .pooled_map1_flat(pooled_map1_flat),
        .pooled_map2_flat(pooled_map2_flat)
    );

    FEATURE_EXTRACTION_STREAM #(
        .ITERATIVE_DIVIDER(1)
    ) feature_inst (
        .clk(clk),
        .reset(reset),
        .start(feature_start),
        .data_valid(feature_data_valid),
        .data_in((state == STREAM_MAP2)
                 ? pooled_map2_flat[stream_index*32 +: 32]
                 : pooled_map1_flat[stream_index*32 +: 32]),
        .input_ready(input_ready),
        .sum1(sum1),
        .sum2(sum2),
        .max1(max1),
        .max2(max2),
        .min1(min1),
        .min2(min2),
        .average1(average1),
        .average2(average2),
        .done(feature_done)
    );

    assign feature_data_valid =
        ((state == STREAM_MAP1) || (state == STREAM_MAP2)) &&
        input_ready;

    assign done = (state == FINISH);

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            stream_index <= 6'd0;
            conv_start <= 1'b0;
            feature_start <= 1'b0;
        end else begin
            conv_start <= 1'b0;
            feature_start <= 1'b0;

            case (state)
                IDLE: begin
                    if (start) begin
                        conv_start <= 1'b1;
                        state <= START_CONV;
                    end
                end

                START_CONV: begin
                    state <= WAIT_CONV;
                end

                WAIT_CONV: begin
                    if (conv_done) begin
                        stream_index <= 6'd0;
                        feature_start <= 1'b1;
                        state <= STREAM_MAP1;
                    end
                end

                STREAM_MAP1: begin
                    if (input_ready) begin
                        if (stream_index == 6'd48) begin
                            stream_index <= 6'd0;
                            state <= STREAM_MAP2;
                        end else begin
                            stream_index <= stream_index + 1'b1;
                        end
                    end
                end

                STREAM_MAP2: begin
                    if (feature_done)
                        state <= FINISH;
                    if (input_ready) begin
                        if (stream_index != 6'd48)
                            stream_index <= stream_index + 1'b1;
                    end
                end

                FINISH: begin
                    if (!start)
                        state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule

// ===== rtl/image_conv_controller.v =====


module IMAGE_CONV_CONTROLLER (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [1:0] mode,
    input wire [71:0] weight_kernel,

    output wire done,
    output reg [7:0] windows_processed,
    output wire [6271:0] feature_map_flat
);

    localparam IDLE        = 3'd0;
    localparam WAIT_WINDOW = 3'd1;
    localparam START_CONV  = 3'd2;
    localparam WAIT_CONV   = 3'd3;
    localparam ADVANCE     = 3'd4;
    localparam FINISH      = 3'd5;

    reg [2:0] state;

    reg window_start;
    reg window_ready;
    reg conv_start;

    wire [71:0] pixel_window;

    wire [3:0] window_x;
    wire [3:0] window_y;

    wire window_valid;
    wire window_done;

    wire signed [31:0] conv_result;
    wire conv_done;

    // 14 x 14 convolution feature map
    reg signed [31:0] feature_map [0:195];
    integer i;

    genvar g;

generate
    for (g = 0; g < 196; g = g + 1) begin
        assign feature_map_flat[g*32 +: 32] = feature_map[g];
    end
endgenerate

    assign done = (state == FINISH);

    // Image sliding-window generator
    SLIDING_WINDOW window_inst (
        .clk(clk),
        .reset(reset),
        .start(window_start),
        .window_ready(window_ready),

        .pixel_window(pixel_window),

        .window_x(window_x),
        .window_y(window_y),

        .window_valid(window_valid),
        .done(window_done)
    );

    // Existing 3x3 convolution engine
    CONV3X3_ENGINE conv_inst (
        .clk(clk),
        .reset(reset),
        .start(conv_start),

        .pixel_window(pixel_window),
        .weight_kernel(weight_kernel),
        .mode(mode),

        .conv_result(conv_result),
        .done(conv_done)
    );

    always @(posedge clk) begin

        if (reset) begin
            state <= IDLE;

            window_start <= 0;
            window_ready <= 0;
            conv_start <= 0;

            windows_processed <= 0;

            for (i = 0; i < 196; i = i + 1)
                feature_map[i] <= 0;
        end

        else begin

            // Default pulse signals
            window_start <= 0;
            window_ready <= 0;
            conv_start <= 0;

            case (state)

                IDLE: begin
                    if (start) begin
                        window_start <= 1;
                        windows_processed <= 0;
                        state <= WAIT_WINDOW;
                    end
                end

                WAIT_WINDOW: begin

                    if (window_done) begin
                        state <= FINISH;
                    end

                    else if (window_valid) begin
                        conv_start <= 1;
                        state <= START_CONV;
                    end

                end

                START_CONV: begin
                    state <= WAIT_CONV;
                end

                WAIT_CONV: begin

                    if (conv_done) begin

                        // Store result at the corresponding
                        // 14 x 14 feature-map position.
                        feature_map[
                            window_y * 14 + window_x
                        ] <= conv_result;

                        windows_processed <=
                            windows_processed + 1'b1;

                        window_ready <= 1;
                        state <= ADVANCE;

                    end

                end

                ADVANCE: begin
                    state <= WAIT_WINDOW;
                end

                FINISH: begin
                    state <= FINISH;
                end

                default: begin
                    state <= IDLE;
                end

            endcase

        end
    end

endmodule

// ===== rtl/image_memory.v =====


module IMAGE_MEMORY (
    input wire [7:0] address0,
    input wire [7:0] address1,
    input wire [7:0] address2,
    input wire [7:0] address3,
    input wire [7:0] address4,
    input wire [7:0] address5,
    input wire [7:0] address6,
    input wire [7:0] address7,
    input wire [7:0] address8,

    output wire [7:0] pixel0,
    output wire [7:0] pixel1,
    output wire [7:0] pixel2,
    output wire [7:0] pixel3,
    output wire [7:0] pixel4,
    output wire [7:0] pixel5,
    output wire [7:0] pixel6,
    output wire [7:0] pixel7,
    output wire [7:0] pixel8
);

    reg signed [7:0] image_mem [0:255];

    integer i;

    // Generate a test image with pixel values
    // represented in centered signed INT8 format.
    initial begin
        for (i = 0; i < 256; i = i + 1)
            image_mem[i] = i - 128;
    end

    assign pixel0 = image_mem[address0];
    assign pixel1 = image_mem[address1];
    assign pixel2 = image_mem[address2];

    assign pixel3 = image_mem[address3];
    assign pixel4 = image_mem[address4];
    assign pixel5 = image_mem[address5];

    assign pixel6 = image_mem[address6];
    assign pixel7 = image_mem[address7];
    assign pixel8 = image_mem[address8];

endmodule

// ===== rtl/integrated_approx_mac.v =====


module INTEGRATED_APPROX_MAC (
    input  [36:0] input_bus,
    output reg [32:0] output_bus
);

    wire signed [7:0] X = input_bus[36:29];
    wire signed [7:0] W = input_bus[28:21];
    wire signed [15:0] B = input_bus[20:5];

    wire [1:0] mode = input_bus[4:3];
    wire [2:0] features = input_bus[2:0];

    reg signed [15:0] product;
    reg signed [15:0] approx_product;
    reg signed [31:0] mac_result;

    always @(*) begin

        product = X * W;

        case (mode)
            2'b00: approx_product = product;
            2'b01: approx_product = product & 16'hFFFE;
            2'b10: approx_product = product & 16'hFFFC;
            2'b11: approx_product = product & 16'hFFF8;
            default: approx_product = product;
        endcase

        mac_result =
            {{16{approx_product[15]}}, approx_product}
            + {{16{B[15]}}, B};

        output_bus[31:0] = mac_result;
        output_bus[32] = (features == 3'b111);

    end

endmodule

// ===== rtl/line_buffer_3x3.v =====

module LINE_BUFFER_3X3 (
    input wire clk,
    input wire reset,
    input wire start,

    input wire signed [7:0] input_data,
    input wire input_valid,
    output wire input_ready,

    input wire window_ready,
    output reg window_valid,
    output reg [71:0] pixel_window,
    output reg [7:0] windows_processed,
    output wire done
);

    localparam IDLE = 2'd0;
    localparam RUNNING = 2'd1;
    localparam FINISH = 2'd2;

    reg [1:0] state;
    reg [4:0] row;
    reg [4:0] col;
    reg signed [7:0] row0 [0:15];
    reg signed [7:0] row1 [0:15];
    reg signed [7:0] row2 [0:15];
    integer k;

    reg window_pending;
    reg signed [7:0] payload [0:8];

    assign input_ready = (state == RUNNING) && !window_pending;
    assign done = (state == FINISH);

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            row <= 0;
            col <= 0;
            windows_processed <= 0;
            window_valid <= 0;
            window_pending <= 0;
            pixel_window <= 72'd0;
            for (k = 0; k < 16; k = k + 1) begin
                row0[k] <= 0;
                row1[k] <= 0;
                row2[k] <= 0;
            end
        end else begin
            if (window_pending) begin
                if (window_ready) begin
                    window_pending <= 0;
                    window_valid <= 0;
                    windows_processed <= windows_processed + 1'b1;

                    if (col == 15) begin
                        col <= 0;
                        if (row == 15) begin
                            state <= FINISH;
                        end else begin
                            row <= row + 1'b1;
                        end
                    end else begin
                        col <= col + 1'b1;
                    end

                    if (windows_processed == 8'd195)
                        state <= FINISH;
                end
            end else begin
                case (state)
                    IDLE: begin
                        if (start) begin
                            row <= 0;
                            col <= 0;
                            windows_processed <= 0;
                            state <= RUNNING;
                        end
                    end

                    RUNNING: begin
                        if (input_valid) begin
                            if (row == 0) begin
                                row0[col] <= input_data;
                            end else if (row == 1) begin
                                row1[col] <= input_data;
                            end else begin
                                if ((row >= 3) && (col == 0)) begin
                                    for (k = 0; k < 16; k = k + 1) begin
                                        row0[k] <= row1[k];
                                        row1[k] <= row2[k];
                                        row2[k] <= 0;
                                    end
                                end
                                row2[col] <= input_data;

                                if ((row >= 2) && (col >= 2)) begin
                                    payload[0] <= row0[col-2];
                                    payload[1] <= row0[col-1];
                                    payload[2] <= row0[col];
                                    payload[3] <= row1[col-2];
                                    payload[4] <= row1[col-1];
                                    payload[5] <= row1[col];
                                    payload[6] <= row2[col-2];
                                    payload[7] <= row2[col-1];
                                    payload[8] <= input_data;

                                    pixel_window <= {
                                        input_data,
                                        row2[col-1],
                                        row2[col-2],
                                        row1[col],
                                        row1[col-1],
                                        row1[col-2],
                                        row0[col],
                                        row0[col-1],
                                        row0[col-2]
                                    };
                                    window_valid <= 1'b1;
                                    window_pending <= 1'b1;
                                end
                            end

                            if (!((row >= 2) && (col >= 2))) begin
                                if (col == 15) begin
                                    col <= 0;
                                    if (row == 15)
                                        state <= FINISH;
                                    else
                                        row <= row + 1'b1;
                                end else begin
                                    col <= col + 1'b1;
                                end
                            end
                        end
                    end

                    FINISH: begin
                        if (start) begin
                            row <= 0;
                            col <= 0;
                            windows_processed <= 0;
                            state <= RUNNING;
                        end else begin
                            state <= FINISH;
                        end
                    end
                endcase
            end
        end
    end

endmodule

// ===== rtl/mac_accumulator.v =====


module APPROX_MAC_ACCUMULATOR (
    input wire clk,
    input wire reset,
    input wire clear,
    input wire accumulate,

    input wire signed [7:0] x,
    input wire signed [7:0] w,
    input wire [1:0] mode,

    output reg signed [31:0] accumulator
);

    wire [36:0] mac_input_bus;
    wire [32:0] mac_output_bus;

    assign mac_input_bus = {
        x,
        w,
        16'b0,
        mode,
        3'b000
    };

    INTEGRATED_APPROX_MAC mac_inst (
        .input_bus(mac_input_bus),
        .output_bus(mac_output_bus)
    );

    always @(posedge clk) begin
        if (reset)
            accumulator <= 32'sd0;

        else if (clear)
            accumulator <= 32'sd0;

        else if (accumulate)
            accumulator <= accumulator
                         + $signed(mac_output_bus[31:0]);
    end

endmodule

// ===== rtl/mac_edgeai_inference_top.v =====

`define AI_INPUT_WIDTH 28
`define AI_INPUT_HEIGHT 28
`define AI_CONV_OUT_CHANNELS 8
`define AI_CONV_KERNEL 3
`define AI_POOLED_WIDTH 13
`define AI_POOLED_HEIGHT 13
`define AI_FC_INPUTS 1352
`define AI_NUM_CLASSES 10
`define AI_INPUT_ZERO_POINT 8'd0
`define AI_CONV_ZERO_POINT 8'd0
`define AI_FC_ZERO_POINT 32'd94

module MAC_EDGEAI_INFERENCE_TOP (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [1:0] precision_mode,
    input wire [7:0] input_data,
    input wire input_valid,
    output wire input_ready,
    output wire [3:0] predicted_class,
    output wire done
);
    reg [7:0] conv_weights_mem [0:71];
    reg [31:0] conv_bias_mem [0:7];
    reg [7:0] fc_weights_mem [0:13519];
    reg [31:0] fc_bias_mem [0:9];
    reg [31:0] fc_requant_mem [0:9];
    reg [31:0] conv_requant_mem [0:7];
    wire [575:0] conv_weights_flat;
    wire [255:0] conv_bias_flat;
    wire [255:0] conv_requant_multipliers;
    reg [7:0] fc_weight_data;
    wire [31:0] fc_bias_data;
    wire [319:0] fc_requant_multipliers;
    genvar g0;
    genvar g1;
    genvar g2;
    genvar g3;
    genvar g4;
    wire [13:0] fc_weight_address;
    wire [3:0] fc_bias_address;
    wire inference_input_ready;

    generate
        for (g0 = 0; g0 < 72; g0 = g0 + 1)
            assign conv_weights_flat[g0*8 +: 8] = conv_weights_mem[g0];
        for (g1 = 0; g1 < 8; g1 = g1 + 1)
            assign conv_bias_flat[g1*32 +: 32] = conv_bias_mem[g1];
        for (g4 = 0; g4 < 10; g4 = g4 + 1)
            assign fc_requant_multipliers[g4*32 +: 32] = fc_requant_mem[g4];
        for (g0 = 0; g0 < 8; g0 = g0 + 1)
            assign conv_requant_multipliers[g0*32 +: 32] = conv_requant_mem[g0];
    endgenerate
    wire inference_done;

    assign input_ready = inference_input_ready;
    assign done = inference_done;
    assign fc_bias_data = fc_bias_mem[fc_bias_address];

    always @(posedge clk)
        fc_weight_data <= fc_weights_mem[fc_weight_address];

    initial begin
        $readmemh("model/weights/conv_weights.mem", conv_weights_mem);
        $readmemh("model/weights/conv_bias.mem", conv_bias_mem);
        $readmemh("model/weights/fc_weights.mem", fc_weights_mem);
        $readmemh("model/weights/fc_bias.mem", fc_bias_mem);
        $readmemh("model/weights/conv_requant.mem", conv_requant_mem);
        $readmemh("model/weights/fc_requant.mem", fc_requant_mem);
    end

    AI_INFERENCE_CONTROLLER inference_inst (
        .clk(clk),
        .reset(reset),
        .start(start),
        .input_data(input_data),
        .input_valid(input_valid),
        .precision_mode(precision_mode),
        .input_ready(inference_input_ready),
        .input_zero_point(`AI_INPUT_ZERO_POINT),
        .conv_zero_point(`AI_CONV_ZERO_POINT),
        .conv_weights_flat(conv_weights_flat),
        .conv_bias_flat(conv_bias_flat),
        .conv_requant_multipliers(conv_requant_multipliers),
        .fc_weight_data(fc_weight_data),
        .fc_bias_data(fc_bias_data),
        .fc_requant_multipliers(fc_requant_multipliers),
        .fc_zero_point(`AI_FC_ZERO_POINT),
        .fc_weight_address(fc_weight_address),
        .fc_bias_address(fc_bias_address),
        .predicted_class(predicted_class),
        .done(inference_done)
    );
endmodule

// ===== rtl/mac_edgeai_stream_top.v =====

module MAC_EDGEAI_STREAM_TOP (
    input wire clk,
    input wire reset,
    input wire start,
    input wire signed [7:0] input_data,
    input wire input_valid,
    output wire input_ready,

    input wire [1:0] mode,
    input wire [71:0] filter1_kernel,
    input wire [71:0] filter2_kernel,

    output wire output_valid,
    output wire done,

    output wire signed [37:0] sum1,
    output wire signed [37:0] sum2,
    output wire signed [31:0] max1,
    output wire signed [31:0] max2,
    output wire signed [31:0] min1,
    output wire signed [31:0] min2,
    output wire signed [31:0] average1,
    output wire signed [31:0] average2
);

    wire line_window_valid;
    wire [71:0] line_pixel_window;
    wire line_window_ready;
    wire line_done;
    wire [7:0] line_windows_processed;

    wire conv_window_ready;
    wire conv_valid;
    wire signed [31:0] conv1_data;
    wire signed [31:0] conv2_data;
    wire conv_done;
    wire [7:0] conv_windows_processed;
    wire line_input_ready;

    wire pool_input_ready;
    wire pooled1_valid;
    wire pooled2_valid;
    wire signed [31:0] pooled1_data;
    wire signed [31:0] pooled2_data;
    wire pool_done;
    wire pooled1_ready;
    wire pooled2_ready;
    wire pooled1_accept;
    wire pooled2_accept;

    wire feature_input_ready;
    wire feature_done;
    wire feature_data_valid;
    wire signed [31:0] feature_data_in;

    reg feature_start;
    reg line_start;
    reg conv_start;
    reg [5:0] pooled1_count;
    reg [5:0] pooled2_count;

    assign input_ready = line_input_ready;
    assign output_valid = feature_done;
    assign done = feature_done;

    LINE_BUFFER_3X3 line_inst (
        .clk(clk),
        .reset(reset),
        .start(line_start),
        .input_data(input_data),
        .input_valid(input_valid),
        .input_ready(line_input_ready),
        .window_ready(conv_window_ready),
        .window_valid(line_window_valid),
        .pixel_window(line_pixel_window),
        .windows_processed(line_windows_processed),
        .done(line_done)
    );

    SEQUENTIAL_TWO_FILTER_CONV conv_inst (
        .clk(clk),
        .reset(reset),
        .start(conv_start),
        .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .window_valid(line_window_valid),
        .pixel_window(line_pixel_window),
        .window_ready(conv_window_ready),
        .conv_ready(pool_input_ready),
        .conv_valid(conv_valid),
        .conv1_data(conv1_data),
        .conv2_data(conv2_data),
        .windows_processed(conv_windows_processed),
        .done(conv_done)
    );

    STREAMING_MAXPOOL_2X2 pool_inst (
        .clk(clk),
        .reset(reset),
        .conv1_valid(conv_valid),
        .conv1_data(conv1_data),
        .conv2_valid(conv_valid),
        .conv2_data(conv2_data),
        .input_ready(pool_input_ready),
        .pooled1_ready(pooled1_ready),
        .pooled2_ready(pooled2_ready),
        .pooled1_valid(pooled1_valid),
        .pooled2_valid(pooled2_valid),
        .pooled1_data(pooled1_data),
        .pooled2_data(pooled2_data),
        .done(pool_done)
    );

    assign pooled1_ready =
        feature_input_ready &&
        (pooled1_count < 6'd49);
    assign pooled2_ready =
        feature_input_ready &&
        (pooled1_count == 6'd49) &&
        (pooled2_count < 6'd49);

    assign pooled1_accept = pooled1_valid && pooled1_ready;
    assign pooled2_accept = pooled2_valid && pooled2_ready;

    assign feature_data_valid = pooled1_accept || pooled2_accept;
    assign feature_data_in = pooled2_accept
                           ? pooled2_data
                           : pooled1_data;

    FEATURE_EXTRACTION_STREAM #(
        .ITERATIVE_DIVIDER(1)
    ) feature_inst (
        .clk(clk),
        .reset(reset),
        .start(feature_start),
        .data_valid(feature_data_valid),
        .data_in(feature_data_in),
        .input_ready(feature_input_ready),
        .sum1(sum1),
        .sum2(sum2),
        .max1(max1),
        .max2(max2),
        .min1(min1),
        .min2(min2),
        .average1(average1),
        .average2(average2),
        .done(feature_done)
    );

    always @(posedge clk) begin
        if (reset) begin
            line_start <= 0;
            conv_start <= 0;
            feature_start <= 0;
            pooled1_count <= 0;
            pooled2_count <= 0;
        end else begin
            line_start <= 0;
            conv_start <= 0;
            feature_start <= 0;

            if (start) begin
                line_start <= 1'b1;
                conv_start <= 1'b1;
                feature_start <= 1'b1;
                pooled1_count <= 0;
                pooled2_count <= 0;
            end

            if (pooled1_accept)
                pooled1_count <= pooled1_count + 1'b1;
            if (pooled2_accept)
                pooled2_count <= pooled2_count + 1'b1;
        end
    end

endmodule

// ===== rtl/mac_timing_wrapper.v =====

module MAC_TIMING_WRAPPER (
    input wire clk,
    input wire [36:0] input_bus,
    output reg [32:0] output_bus
);

    reg [36:0] input_reg;
    wire [32:0] mac_output;

    INTEGRATED_APPROX_MAC mac_inst (
        .input_bus(input_reg),
        .output_bus(mac_output)
    );

    always @(posedge clk) begin
        input_reg <= input_bus;
        output_bus <= mac_output;
    end

endmodule

// ===== rtl/maxpool2x2_map.v =====


module MAXPOOL2X2_MAP (
    input wire [6271:0] feature_map_flat,
    output wire [1567:0] pooled_map_flat
);

    genvar row, col;

    generate
        for (row = 0; row < 7; row = row + 1) begin : ROW_LOOP

            for (col = 0; col < 7; col = col + 1) begin : COL_LOOP

                wire signed [31:0] p0;
                wire signed [31:0] p1;
                wire signed [31:0] p2;
                wire signed [31:0] p3;

                wire signed [31:0] pooled_value;

                assign p0 = feature_map_flat[
                    ((2*row)*14 + (2*col))*32 +: 32
                ];

                assign p1 = feature_map_flat[
                    ((2*row)*14 + (2*col+1))*32 +: 32
                ];

                assign p2 = feature_map_flat[
                    ((2*row+1)*14 + (2*col))*32 +: 32
                ];

                assign p3 = feature_map_flat[
                    ((2*row+1)*14 + (2*col+1))*32 +: 32
                ];

                MAXPOOL2X2 pool_inst (
                    .pixel0(p0),
                    .pixel1(p1),
                    .pixel2(p2),
                    .pixel3(p3),
                    .pooled_value(pooled_value)
                );

                assign pooled_map_flat[
                    (row*7+col)*32 +: 32
                ] = pooled_value;

            end
        end
    endgenerate

endmodule

// ===== rtl/maxpool2x2.v =====


module MAXPOOL2X2 (
    input wire signed [31:0] pixel0,
    input wire signed [31:0] pixel1,
    input wire signed [31:0] pixel2,
    input wire signed [31:0] pixel3,

    output reg signed [31:0] pooled_value
);

    always @(*) begin

        pooled_value = pixel0;

        if (pixel1 > pooled_value)
            pooled_value = pixel1;

        if (pixel2 > pooled_value)
            pooled_value = pixel2;

        if (pixel3 > pooled_value)
            pooled_value = pixel3;

    end

endmodule

// ===== rtl/optimized/area_optimized_top.v =====

module AREA_OPTIMIZED_TOP (
    input wire clk,
    input wire reset,
    input wire start,
    input wire signed [7:0] input_data,
    input wire input_valid,
    output wire input_ready,
    input wire [1:0] mode,
    input wire [71:0] filter1_kernel,
    input wire [71:0] filter2_kernel,
    output wire output_valid,
    output wire done,
    output wire [31:0] result_digest
);

    wire line_valid;
    wire [71:0] line_window;
    wire conv_ready;
    wire conv_valid;
    wire signed [31:0] conv1_data;
    wire signed [31:0] conv2_data;

    wire pool_ready;
    wire pool_valid;
    wire signed [31:0] pool1_data;
    wire signed [31:0] pool2_data;
    wire line_ready;
    wire feature_done;

    reg feature_start;
    reg line_start;
    reg conv_start;
    reg pool1_phase;
    reg [5:0] pool1_count;
    reg [5:0] pool2_count;
    reg signed [31:0] fifo2 [0:48];
    reg [5:0] fifo2_write;
    reg [5:0] fifo2_read;
    integer k;

    wire feature_ready;
    wire feature_valid;
    wire signed [31:0] feature_data;
    wire signed [37:0] sum1;
    wire signed [37:0] sum2;
    wire signed [31:0] max1;
    wire signed [31:0] max2;
    wire signed [31:0] min1;
    wire signed [31:0] min2;
    wire signed [31:0] average1;
    wire signed [31:0] average2;

    assign input_ready = line_ready;
    assign output_valid = feature_done;
    assign done = feature_done;
    assign pool_ready = pool1_phase
                      ? (feature_ready && pool2_count < 49)
                      : (feature_ready && pool1_count < 49);
    assign feature_data =
        pool1_phase ? fifo2[fifo2_read] : pool1_data;
    assign feature_valid =
        feature_ready &&
        (pool1_phase
         ? ((pool2_count < 49) &&
            (fifo2_read < fifo2_write))
         : (pool_valid &&
            (pool1_count < 49)));

    LINE_BUFFER_3X3 line_inst (
        .clk(clk),
        .reset(reset),
        .start(line_start),
        .input_data(input_data),
        .input_valid(input_valid),
        .input_ready(line_ready),
        .window_ready(conv_ready),
        .window_valid(line_valid),
        .pixel_window(line_window),
        .windows_processed(),
        .done()
    );

    SEQUENTIAL_TWO_FILTER_CONV conv_inst (
        .clk(clk),
        .reset(reset),
        .start(conv_start),
        .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .window_valid(line_valid),
        .pixel_window(line_window),
        .window_ready(conv_ready),
        .conv_ready(pool_ready),
        .conv_valid(conv_valid),
        .conv1_data(conv1_data),
        .conv2_data(conv2_data),
        .windows_processed(),
        .done()
    );

    STREAMING_POOL_DIRECT pool_inst (
        .clk(clk),
        .reset(reset || start),
        .conv_valid(conv_valid),
        .conv1_data(conv1_data),
        .conv2_data(conv2_data),
        .input_ready(),
        .pooled_ready(pool_ready),
        .pooled_valid(pool_valid),
        .pooled1_data(pool1_data),
        .pooled2_data(pool2_data),
        .done()
    );

    FEATURE_EXTRACTION_STREAM #(
        .ITERATIVE_DIVIDER(1)
    ) feature_inst (
        .clk(clk),
        .reset(reset),
        .start(feature_start),
        .data_valid(feature_valid),
        .data_in(feature_data),
        .input_ready(feature_ready),
        .sum1(sum1),
        .sum2(sum2),
        .max1(max1),
        .max2(max2),
        .min1(min1),
        .min2(min2),
        .average1(average1),
        .average2(average2),
        .done(feature_done)
    );

    assign result_digest =
        sum1[31:0] ^ sum2[31:0] ^
        {26'b0, sum1[37:32]} ^ {26'b0, sum2[37:32]} ^
        max1 ^ max2 ^ min1 ^ min2 ^
        average1 ^ average2;

    always @(posedge clk) begin
        if (reset) begin
            line_start <= 0;
            conv_start <= 0;
            feature_start <= 0;
            pool1_phase <= 0;
            pool1_count <= 0;
            pool2_count <= 0;
            fifo2_write <= 0;
            fifo2_read <= 0;
            for (k = 0; k < 49; k = k + 1)
                fifo2[k] <= 0;
        end else begin
            line_start <= 0;
            conv_start <= 0;
            feature_start <= 0;

            if (start) begin
                line_start <= 1;
                conv_start <= 1;
                feature_start <= 1;
                pool1_phase <= 0;
                pool1_count <= 0;
                pool2_count <= 0;
            end

            if (pool_valid && !pool1_phase) begin
                fifo2[fifo2_write] <= pool2_data;
                fifo2_write <= fifo2_write + 1;
            end

            if (!pool1_phase) begin
                if (pool_valid && feature_ready && pool1_count < 49) begin
                    pool1_count <= pool1_count + 1;
                    if (pool1_count == 48) begin
                        pool1_phase <= 1;
                        fifo2_read <= 0;
                    end
                end
            end else begin
                if (feature_ready && pool2_count < 49) begin
                    pool2_count <= pool2_count + 1;
                    fifo2_read <= fifo2_read + 1;
                end
            end
        end
    end
endmodule

// ===== rtl/optimized/streaming_pool_direct.v =====

module STREAMING_POOL_DIRECT (
    input wire clk,
    input wire reset,
    input wire conv_valid,
    input wire signed [31:0] conv1_data,
    input wire signed [31:0] conv2_data,
    output wire input_ready,
    input wire pooled_ready,
    output reg pooled_valid,
    output reg signed [31:0] pooled1_data,
    output reg signed [31:0] pooled2_data,
    output wire done
);

    reg [4:0] row;
    reg [4:0] col;
    reg signed [31:0] even_row1 [0:13];
    reg signed [31:0] even_row2 [0:13];
    reg signed [31:0] odd_left1;
    reg signed [31:0] odd_left2;
    reg pending;
    integer k;

    assign input_ready = !pending;
    assign done = (row == 5'd13) && (col == 5'd13) && pending;

    always @(posedge clk) begin
        if (reset) begin
            row <= 0;
            col <= 0;
            pending <= 0;
            pooled_valid <= 0;
            pooled1_data <= 0;
            pooled2_data <= 0;
            odd_left1 <= 0;
            odd_left2 <= 0;
            for (k = 0; k < 14; k = k + 1) begin
                even_row1[k] <= 0;
                even_row2[k] <= 0;
            end
        end else begin
            pooled_valid <= 0;

            if (pending && pooled_ready) begin
                pending <= 0;
            end

            if (input_ready && conv_valid) begin
                if (row[0] == 0) begin
                    even_row1[col] <= conv1_data;
                    even_row2[col] <= conv2_data;
                end else if (col[0] == 0) begin
                    odd_left1 <= conv1_data;
                    odd_left2 <= conv2_data;
                end else begin
                    pooled1_data <=
                        ((even_row1[col-1] > even_row1[col])
                         ? even_row1[col-1] : even_row1[col]) >
                        ((odd_left1 > conv1_data)
                         ? odd_left1 : conv1_data)
                        ? ((even_row1[col-1] > even_row1[col])
                           ? even_row1[col-1] : even_row1[col])
                        : ((odd_left1 > conv1_data)
                           ? odd_left1 : conv1_data);
                    pooled2_data <=
                        ((even_row2[col-1] > even_row2[col])
                         ? even_row2[col-1] : even_row2[col]) >
                        ((odd_left2 > conv2_data)
                         ? odd_left2 : conv2_data)
                        ? ((even_row2[col-1] > even_row2[col])
                           ? even_row2[col-1] : even_row2[col])
                        : ((odd_left2 > conv2_data)
                           ? odd_left2 : conv2_data);
                    pending <= 1;
                    pooled_valid <= 1;
                end

                if (col == 13) begin
                    col <= 0;
                    if (row != 13)
                        row <= row + 1;
                end else begin
                    col <= col + 1;
                end
            end
        end
    end
endmodule

// ===== rtl/optimized/timing_optimized_top.v =====

module TIMING_OPTIMIZED_TOP (
    input wire clk,
    input wire reset,
    input wire start,
    input wire signed [7:0] input_data,
    input wire input_valid,
    output wire input_ready,
    input wire [1:0] mode,
    input wire [71:0] filter1_kernel,
    input wire [71:0] filter2_kernel,
    output wire output_valid,
    output wire done,
    output wire [31:0] result_digest
);

    wire area_output_valid;
    wire area_done;
    wire [31:0] area_digest;
    reg [31:0] digest_stage1;
    reg [31:0] digest_stage2;
    reg valid_stage1;
    reg valid_stage2;

    AREA_OPTIMIZED_TOP area_inst (
        .clk(clk),
        .reset(reset),
        .start(start),
        .input_data(input_data),
        .input_valid(input_valid),
        .input_ready(input_ready),
        .mode(mode),
        .filter1_kernel(filter1_kernel),
        .filter2_kernel(filter2_kernel),
        .output_valid(area_output_valid),
        .done(area_done),
        .result_digest(area_digest)
    );

    assign result_digest = digest_stage2;
    assign output_valid = valid_stage2;
    assign done = valid_stage2;

    always @(posedge clk) begin
        if (reset) begin
            digest_stage1 <= 0;
            digest_stage2 <= 0;
            valid_stage1 <= 0;
            valid_stage2 <= 0;
        end else begin
            digest_stage1 <= area_digest;
            valid_stage1 <= area_output_valid;
            digest_stage2 <= digest_stage1;
            valid_stage2 <= valid_stage1;
        end
    end
endmodule

// ===== rtl/sequential_two_filter_conv.v =====

module SEQUENTIAL_TWO_FILTER_CONV (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [1:0] mode,
    input wire [71:0] filter1_kernel,
    input wire [71:0] filter2_kernel,

    input wire window_valid,
    input wire [71:0] pixel_window,
    output wire window_ready,

    input wire conv_ready,
    output reg conv_valid,
    output reg signed [31:0] conv1_data,
    output reg signed [31:0] conv2_data,

    output reg [7:0] windows_processed,
    output wire done
);

    localparam IDLE = 3'd0;
    localparam WAIT_WINDOW = 3'd1;
    localparam CLEAR1 = 3'd2;
    localparam RUN1 = 3'd3;
    localparam CLEAR2 = 3'd4;
    localparam RUN2 = 3'd5;
    localparam HOLD_OUTPUT = 3'd6;
    localparam FINISH = 3'd7;

    reg [2:0] state;
    reg [3:0] index;
    reg [71:0] active_window;
    reg [71:0] active_kernel;
    reg signed [31:0] accumulator1;
    reg signed [31:0] accumulator2;
    reg signed [31:0] filter1_accumulator;
    wire signed [7:0] selected_pixel;
    wire signed [7:0] selected_weight;
    wire [36:0] mac_input;
    wire [32:0] mac_output;

    assign window_ready = (state == WAIT_WINDOW);
    assign done = (state == FINISH);

    assign selected_pixel = active_window[index*8 +: 8];
    assign selected_weight = active_kernel[index*8 +: 8];

    assign mac_input = {
        selected_pixel,
        selected_weight,
        16'b0,
        mode,
        3'b000
    };

    INTEGRATED_APPROX_MAC mac_inst (
        .input_bus(mac_input),
        .output_bus(mac_output)
    );

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            index <= 0;
            active_window <= 0;
            active_kernel <= 0;
            accumulator1 <= 0;
            accumulator2 <= 0;
            filter1_accumulator <= 0;
            conv_valid <= 0;
            conv1_data <= 0;
            conv2_data <= 0;
            windows_processed <= 0;
        end else begin
            conv_valid <= 0;
            case (state)
                IDLE: begin
                    if (start)
                        state <= WAIT_WINDOW;
                end

                WAIT_WINDOW: begin
                    if (window_valid) begin
                        active_window <= pixel_window;
                        active_kernel <= filter1_kernel;
                        index <= 0;
                        state <= CLEAR1;
                    end
                end

                CLEAR1: begin
                    accumulator1 <= 0;
                    index <= 0;
                    state <= RUN1;
                end

                RUN1: begin
                    active_kernel <= filter1_kernel;
                    if (index == 4'd8) begin
                        filter1_accumulator <= accumulator1 + $signed(mac_output[31:0]);
                        active_kernel <= filter2_kernel;
                        index <= 0;
                        state <= CLEAR2;
                    end else begin
                        accumulator1 <= accumulator1 + $signed(mac_output[31:0]);
                        index <= index + 1'b1;
                    end
                end

                CLEAR2: begin
                    accumulator2 <= 0;
                    index <= 0;
                    state <= RUN2;
                end

                RUN2: begin
                    active_kernel <= filter2_kernel;
                    if (index == 4'd8) begin
                        conv1_data <= (filter1_accumulator < 0)
                                    ? 32'sd0
                                    : filter1_accumulator;

                        conv2_data <= ((accumulator2 +
                            $signed(mac_output[31:0])) < 0)
                                    ? 32'sd0
                                    : (accumulator2 +
                                       $signed(mac_output[31:0]));

                        state <= HOLD_OUTPUT;
                    end else begin
                        accumulator2 <= accumulator2 + $signed(mac_output[31:0]);
                        index <= index + 1'b1;
                    end
                end

                HOLD_OUTPUT: begin
                    if (conv_ready) begin
                        conv_valid <= 1'b1;
                        windows_processed <= windows_processed + 1'b1;
                        if (windows_processed == 8'd195)
                            state <= FINISH;
                        else
                            state <= WAIT_WINDOW;
                    end
                end

                FINISH: begin
                    if (start) begin
                        index <= 0;
                        accumulator1 <= 0;
                        accumulator2 <= 0;
                        filter1_accumulator <= 0;
                        windows_processed <= 0;
                        state <= WAIT_WINDOW;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule

// ===== rtl/sliding_window.v =====


module SLIDING_WINDOW (
    input wire clk,
    input wire reset,
    input wire start,
    input wire window_ready,

    output wire [71:0] pixel_window,

    output reg [3:0] window_x,
    output reg [3:0] window_y,

    output reg window_valid,
    output reg done
);

    // Calculate starting addresses for each image row.
    wire [7:0] row0_base = {window_y, 4'b0000};
    wire [7:0] row1_base = row0_base + 8'd16;
    wire [7:0] row2_base = row0_base + 8'd32;

    wire [7:0] col_base = {4'b0000, window_x};

    // Nine pixel addresses.
    wire [7:0] addr0 = row0_base + col_base;
    wire [7:0] addr1 = addr0 + 8'd1;
    wire [7:0] addr2 = addr0 + 8'd2;

    wire [7:0] addr3 = row1_base + col_base;
    wire [7:0] addr4 = addr3 + 8'd1;
    wire [7:0] addr5 = addr3 + 8'd2;

    wire [7:0] addr6 = row2_base + col_base;
    wire [7:0] addr7 = addr6 + 8'd1;
    wire [7:0] addr8 = addr6 + 8'd2;

    // Pixel outputs from image memory.
    wire [7:0] p0, p1, p2;
    wire [7:0] p3, p4, p5;
    wire [7:0] p6, p7, p8;

    IMAGE_MEMORY memory_inst (
        .address0(addr0),
        .address1(addr1),
        .address2(addr2),

        .address3(addr3),
        .address4(addr4),
        .address5(addr5),

        .address6(addr6),
        .address7(addr7),
        .address8(addr8),

        .pixel0(p0),
        .pixel1(p1),
        .pixel2(p2),

        .pixel3(p3),
        .pixel4(p4),
        .pixel5(p5),

        .pixel6(p6),
        .pixel7(p7),
        .pixel8(p8)
    );

    // Packed window:
    // [7:0]   = top-left
    // [15:8]  = top-middle
    // [23:16] = top-right
    // [31:24] = middle-left
    // [39:32] = center
    // [47:40] = middle-right
    // [55:48] = bottom-left
    // [63:56] = bottom-middle
    // [71:64] = bottom-right

    assign pixel_window = {
        p8, p7, p6,
        p5, p4, p3,
        p2, p1, p0
    };

    // Window controller.
    always @(posedge clk) begin

        if (reset) begin
            window_x <= 0;
            window_y <= 0;
            window_valid <= 0;
            done <= 0;
        end

        else begin

            done <= 0;

            if (!window_valid) begin

                if (start) begin
                    window_x <= 0;
                    window_y <= 0;
                    window_valid <= 1;
                end

            end

            else if (window_ready) begin

                if (window_x == 13) begin

                    window_x <= 0;

                    if (window_y == 13) begin
                        window_valid <= 0;
                        done <= 1;
                    end

                    else begin
                        window_y <= window_y + 1'b1;
                    end

                end

                else begin
                    window_x <= window_x + 1'b1;
                end

            end

        end
    end

endmodule

// ===== rtl/streaming_maxpool_2x2.v =====

module STREAMING_MAXPOOL_2X2 (
    input wire clk,
    input wire reset,

    input wire conv1_valid,
    input wire signed [31:0] conv1_data,
    input wire conv2_valid,
    input wire signed [31:0] conv2_data,
    output wire input_ready,

    input wire pooled1_ready,
    input wire pooled2_ready,
    output reg pooled1_valid,
    output reg pooled2_valid,
    output reg signed [31:0] pooled1_data,
    output reg signed [31:0] pooled2_data,
    output wire done
);

    reg [4:0] row;
    reg [4:0] col;
    reg signed [31:0] even_row1 [0:13];
    reg signed [31:0] even_row2 [0:13];
    reg signed [31:0] odd_left1;
    reg signed [31:0] odd_left2;
    reg [5:0] write_index1;
    reg [5:0] write_index2;
    reg [5:0] read_index1;
    reg [5:0] read_index2;
    reg signed [31:0] fifo1 [0:48];
    reg signed [31:0] fifo2 [0:48];
    integer k;

    wire signed [31:0] pool1_top;
    wire signed [31:0] pool1_left;
    wire signed [31:0] pool1_max1;
    wire signed [31:0] pool1_max2;
    wire signed [31:0] pool2_top;
    wire signed [31:0] pool2_left;
    wire signed [31:0] pool2_max1;
    wire signed [31:0] pool2_max2;

    assign input_ready = 1'b1;
    assign pool1_top = (even_row1[(col == 0) ? 0 : col-1] >
                        even_row1[col])
                     ? even_row1[(col == 0) ? 0 : col-1] : even_row1[col];
    assign pool1_left = (odd_left1 > pool1_top)
                      ? odd_left1 : pool1_top;
    assign pool1_max1 = pool1_left;
    assign pool1_max2 = (conv1_data > pool1_max1)
                      ? conv1_data : pool1_max1;

    assign pool2_top = (even_row2[(col == 0) ? 0 : col-1] >
                        even_row2[col])
                     ? even_row2[(col == 0) ? 0 : col-1] : even_row2[col];
    assign pool2_left = (odd_left2 > pool2_top)
                      ? odd_left2 : pool2_top;
    assign pool2_max1 = pool2_left;
    assign pool2_max2 = (conv2_data > pool2_max1)
                      ? conv2_data : pool2_max1;
    assign done = (read_index1 == 6'd49) &&
                  (read_index2 == 6'd49);

    always @(posedge clk) begin
        if (reset) begin
            row <= 0;
            col <= 0;
            write_index1 <= 0;
            write_index2 <= 0;
            read_index1 <= 0;
            read_index2 <= 0;
            pooled1_valid <= 0;
            pooled2_valid <= 0;
            pooled1_data <= 0;
            pooled2_data <= 0;
            odd_left1 <= 0;
            odd_left2 <= 0;
            for (k = 0; k < 14; k = k + 1) begin
                even_row1[k] <= 0;
                even_row2[k] <= 0;
            end
            for (k = 0; k < 49; k = k + 1) begin
                fifo1[k] <= 0;
                fifo2[k] <= 0;
            end
        end else begin
            pooled1_valid <= 0;
            pooled2_valid <= 0;

            if ((read_index1 < write_index1) && pooled1_ready) begin
                pooled1_data <= fifo1[read_index1];
                pooled1_valid <= 1'b1;
                read_index1 <= read_index1 + 1'b1;
            end

            if ((read_index2 < write_index2) && pooled2_ready) begin
                pooled2_data <= fifo2[read_index2];
                pooled2_valid <= 1'b1;
                read_index2 <= read_index2 + 1'b1;
            end

            if (input_ready && conv1_valid && conv2_valid) begin
                if ((row[0] == 1'b0)) begin
                    even_row1[col] <= conv1_data;
                    even_row2[col] <= conv2_data;
                end else if (col[0] == 1'b0) begin
                    odd_left1 <= conv1_data;
                    odd_left2 <= conv2_data;
                end else begin
                    if (write_index1 < 6'd49)
                        fifo1[write_index1] <= pool1_max2;
                    if (write_index2 < 6'd49)
                        fifo2[write_index2] <= pool2_max2;
                    if (write_index1 < 6'd49)
                        write_index1 <= write_index1 + 1'b1;
                    if (write_index2 < 6'd49)
                        write_index2 <= write_index2 + 1'b1;
                end

                if (col == 13) begin
                    col <= 0;
                    if (row == 13)
                        row <= 0;
                    else
                        row <= row + 1'b1;
                end else begin
                    col <= col + 1'b1;
                end
            end
        end
    end

endmodule

// ===== rtl/two_filter_conv_controller.v =====


module TWO_FILTER_CONV_CONTROLLER (
    input wire clk,
    input wire reset,
    input wire start,
    input wire [1:0] mode,

    input wire [71:0] filter1_kernel,
    input wire [71:0] filter2_kernel,

    output reg [6271:0] feature_map1_flat,
    output reg [6271:0] feature_map2_flat,

    output wire [7:0] windows_processed,
    output wire done
);

    reg [2:0] state;

    localparam IDLE          = 3'd0;
    localparam START_FILTER1 = 3'd1;
    localparam WAIT_FILTER1  = 3'd2;
    localparam RESET_CORE    = 3'd3;
    localparam START_FILTER2 = 3'd4;
    localparam WAIT_FILTER2  = 3'd5;
    localparam FINISH        = 3'd6;

    wire core_reset;
    wire core_start;

    // Registered kernel selection
    reg [71:0] active_kernel;

    wire core_done;
    wire [6271:0] core_feature_map;

    assign core_reset = reset || (state == RESET_CORE);

    assign core_start =
        (state == START_FILTER1) ||
        (state == START_FILTER2);

    // The selected kernel remains stable during each run
    assign done = (state == FINISH);

    // Shared convolution hardware
    IMAGE_CONV_CONTROLLER conv_core (
        .clk(clk),
        .reset(core_reset),
        .start(core_start),
        .mode(mode),
        .weight_kernel(active_kernel),
        .done(core_done),
        .windows_processed(windows_processed),
        .feature_map_flat(core_feature_map)
    );

    always @(posedge clk) begin

        if (reset) begin

            state <= IDLE;

            active_kernel <= 72'b0;

            feature_map1_flat <= 6272'b0;
            feature_map2_flat <= 6272'b0;

        end

        else begin

            case (state)

                IDLE: begin

                    if (start) begin
                        active_kernel <= filter1_kernel;
                        state <= START_FILTER1;
                    end

                end

                START_FILTER1: begin

                    state <= WAIT_FILTER1;

                end

                WAIT_FILTER1: begin

                    if (core_done) begin

                        feature_map1_flat <= core_feature_map;

                        state <= RESET_CORE;

                    end

                end

                RESET_CORE: begin

                    // Load Filter 2 while the core is reset
                    active_kernel <= filter2_kernel;

                    state <= START_FILTER2;

                end

                START_FILTER2: begin

                    state <= WAIT_FILTER2;

                end

                WAIT_FILTER2: begin

                    if (core_done) begin

                        feature_map2_flat <= core_feature_map;

                        state <= FINISH;

                    end

                end

                FINISH: begin

                    state <= FINISH;

                end

                default: begin

                    state <= IDLE;

                end

            endcase

        end

    end

endmodule

// ===== rtl/two_filter_maxpool.v =====


module TWO_FILTER_MAXPOOL (

    input wire [6271:0] feature_map1_flat,
    input wire [6271:0] feature_map2_flat,

    output wire [1567:0] pooled_map1_flat,
    output wire [1567:0] pooled_map2_flat

);

    // Pooling for Filter 1
    MAXPOOL2X2_MAP pool_filter1 (

        .feature_map_flat(feature_map1_flat),
        .pooled_map_flat(pooled_map1_flat)

    );

    // Pooling for Filter 2
    MAXPOOL2X2_MAP pool_filter2 (

        .feature_map_flat(feature_map2_flat),
        .pooled_map_flat(pooled_map2_flat)

    );

endmodule
