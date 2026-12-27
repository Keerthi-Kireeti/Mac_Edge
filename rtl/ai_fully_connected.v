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
