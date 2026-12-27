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
