module STREAMING_MAXPOOL_2X2 (
    input wire clk,
    input wire reset,

    input wire conv1_valid,
    input wire signed [31:0] conv1_data,
    input wire conv2_valid,
    input wire signed [31:0] conv2_data,
    output wire input_ready,

    input wire pooled1_ready,
    input wire pooled2_ready,
    output reg pooled1_valid,
    output reg pooled2_valid,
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
    reg [5:0] write_index1;
    reg [5:0] write_index2;
    reg [5:0] read_index1;
    reg [5:0] read_index2;
    reg signed [31:0] fifo1 [0:48];
    reg signed [31:0] fifo2 [0:48];
    integer k;

    wire signed [31:0] pool1_top;
    wire signed [31:0] pool1_left;
    wire signed [31:0] pool1_max1;
    wire signed [31:0] pool1_max2;
    wire signed [31:0] pool2_top;
    wire signed [31:0] pool2_left;
    wire signed [31:0] pool2_max1;
    wire signed [31:0] pool2_max2;

    assign input_ready = 1'b1;
    assign pool1_top = (even_row1[(col == 0) ? 0 : col-1] >
                        even_row1[col])
                     ? even_row1[(col == 0) ? 0 : col-1] : even_row1[col];
    assign pool1_left = (odd_left1 > pool1_top)
                      ? odd_left1 : pool1_top;
    assign pool1_max1 = pool1_left;
    assign pool1_max2 = (conv1_data > pool1_max1)
                      ? conv1_data : pool1_max1;

    assign pool2_top = (even_row2[(col == 0) ? 0 : col-1] >
                        even_row2[col])
                     ? even_row2[(col == 0) ? 0 : col-1] : even_row2[col];
    assign pool2_left = (odd_left2 > pool2_top)
                      ? odd_left2 : pool2_top;
    assign pool2_max1 = pool2_left;
    assign pool2_max2 = (conv2_data > pool2_max1)
                      ? conv2_data : pool2_max1;
    assign done = (read_index1 == 6'd49) &&
                  (read_index2 == 6'd49);

    always @(posedge clk) begin
        if (reset) begin
            row <= 0;
            col <= 0;
            write_index1 <= 0;
            write_index2 <= 0;
            read_index1 <= 0;
            read_index2 <= 0;
            pooled1_valid <= 0;
            pooled2_valid <= 0;
            pooled1_data <= 0;
            pooled2_data <= 0;
            odd_left1 <= 0;
            odd_left2 <= 0;
            for (k = 0; k < 14; k = k + 1) begin
                even_row1[k] <= 0;
                even_row2[k] <= 0;
            end
            for (k = 0; k < 49; k = k + 1) begin
                fifo1[k] <= 0;
                fifo2[k] <= 0;
            end
        end else begin
            pooled1_valid <= 0;
            pooled2_valid <= 0;

            if ((read_index1 < write_index1) && pooled1_ready) begin
                pooled1_data <= fifo1[read_index1];
                pooled1_valid <= 1'b1;
                read_index1 <= read_index1 + 1'b1;
            end

            if ((read_index2 < write_index2) && pooled2_ready) begin
                pooled2_data <= fifo2[read_index2];
                pooled2_valid <= 1'b1;
                read_index2 <= read_index2 + 1'b1;
            end

            if (input_ready && conv1_valid && conv2_valid) begin
                if ((row[0] == 1'b0)) begin
                    even_row1[col] <= conv1_data;
                    even_row2[col] <= conv2_data;
                end else if (col[0] == 1'b0) begin
                    odd_left1 <= conv1_data;
                    odd_left2 <= conv2_data;
                end else begin
                    if (write_index1 < 6'd49)
                        fifo1[write_index1] <= pool1_max2;
                    if (write_index2 < 6'd49)
                        fifo2[write_index2] <= pool2_max2;
                    if (write_index1 < 6'd49)
                        write_index1 <= write_index1 + 1'b1;
                    if (write_index2 < 6'd49)
                        write_index2 <= write_index2 + 1'b1;
                end

                if (col == 13) begin
                    col <= 0;
                    if (row == 13)
                        row <= 0;
                    else
                        row <= row + 1'b1;
                end else begin
                    col <= col + 1'b1;
                end
            end
        end
    end

endmodule
