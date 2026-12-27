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
