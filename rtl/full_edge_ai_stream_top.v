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
