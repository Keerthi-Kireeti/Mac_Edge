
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
