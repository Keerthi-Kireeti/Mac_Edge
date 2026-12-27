
module MAXPOOL2X2_MAP (
    input wire [6271:0] feature_map_flat,
    output wire [1567:0] pooled_map_flat
);

    genvar row, col;

    generate
        for (row = 0; row < 7; row = row + 1) begin : ROW_LOOP

            for (col = 0; col < 7; col = col + 1) begin : COL_LOOP

                wire signed [31:0] p0;
                wire signed [31:0] p1;
                wire signed [31:0] p2;
                wire signed [31:0] p3;

                wire signed [31:0] pooled_value;

                assign p0 = feature_map_flat[
                    ((2*row)*14 + (2*col))*32 +: 32
                ];

                assign p1 = feature_map_flat[
                    ((2*row)*14 + (2*col+1))*32 +: 32
                ];

                assign p2 = feature_map_flat[
                    ((2*row+1)*14 + (2*col))*32 +: 32
                ];

                assign p3 = feature_map_flat[
                    ((2*row+1)*14 + (2*col+1))*32 +: 32
                ];

                MAXPOOL2X2 pool_inst (
                    .pixel0(p0),
                    .pixel1(p1),
                    .pixel2(p2),
                    .pixel3(p3),
                    .pooled_value(pooled_value)
                );

                assign pooled_map_flat[
                    (row*7+col)*32 +: 32
                ] = pooled_value;

            end
        end
    endgenerate

endmodule
