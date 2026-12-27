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
