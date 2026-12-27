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
