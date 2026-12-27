
module TWO_FILTER_MAXPOOL (

    input wire [6271:0] feature_map1_flat,
    input wire [6271:0] feature_map2_flat,

    output wire [1567:0] pooled_map1_flat,
    output wire [1567:0] pooled_map2_flat

);

    // Pooling for Filter 1
    MAXPOOL2X2_MAP pool_filter1 (

        .feature_map_flat(feature_map1_flat),
        .pooled_map_flat(pooled_map1_flat)

    );

    // Pooling for Filter 2
    MAXPOOL2X2_MAP pool_filter2 (

        .feature_map_flat(feature_map2_flat),
        .pooled_map_flat(pooled_map2_flat)

    );

endmodule
