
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
