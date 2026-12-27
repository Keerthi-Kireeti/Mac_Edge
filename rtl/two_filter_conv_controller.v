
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
