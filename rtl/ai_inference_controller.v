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
