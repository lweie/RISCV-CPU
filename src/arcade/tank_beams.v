// Pixel overlay: spans 0..7 belong to P1, spans 8..15 belong to P2.
// Word 0 = {valid, wide, 10'b0, y0, x0}, word 1 = {12'b0, y1, x1},
// word 2 = {12'b0, sin, cos}. All fields are 10 bits, sin/cos signed Q8.
// The CPU clips endpoints and publishes cleared slots for unused spans.
module tank_beams(
    input wire [9:0] x, y,
    input wire [1535:0] data,
    output reg [11:0] rgb,
    output wire laser_pixel
);
    // Match LASER_HALF_WIDTH in tank_beams.h. Pixel centres at +/-16
    // are inside the 33-pixel stripe. Q8 thresholds sit between pixels.
    localparam [10:0] LASER_HALF_WIDTH = 11'd16;
    localparam signed [20:0] LASER_EDGE = LASER_HALF_WIDTH * 256 + 128;
    wire [15:0] rim, glow, core, laser;
    wire in_arena = x>=16 && x<=624 && y>=48 && y<=464;
    assign laser_pixel = in_arena && |laser;
    genvar k;
    generate for (k=0; k<16; k=k+1) begin : stroke
        wire [95:0] span = data[96*k +: 96];
        wire [9:0] x0=span[9:0], y0=span[19:10];
        wire [9:0] x1=span[41:32], y1=span[51:42];
        wire wide=span[30];
        wire signed [9:0] ux=span[73:64], uy=span[83:74];
        wire signed [10:0] px=$signed({1'b0,x})-$signed({1'b0,x0});
        wire signed [10:0] py=$signed({1'b0,y})-$signed({1'b0,y0});
        // Perpendicular pixel distance in Q8, two products per span.
        wire signed [20:0] a=px*uy, b=py*ux;
        wire signed [20:0] d=a-b;
        wire [10:0] pad=wide ? LASER_HALF_WIDTH : 11'd1;
        wire in_box = span[31] &&
            x+pad >= (x0<x1 ? x0:x1) && x <= (x0>x1 ? x0:x1)+pad &&
            y+pad >= (y0<y1 ? y0:y1) && y <= (y0>y1 ? y0:y1)+pad;
        wire signed [20:0] radius=wide ? LASER_EDGE : 21'sd384;
        assign rim[k] = in_box && d > -radius && d < radius;
        assign laser[k] = wide && rim[k];
        assign glow[k] = in_box && wide && d > -21'sd2944 && d < 21'sd2944;
        assign core[k] = in_box && (wide ? (d > -21'sd1152 && d < 21'sd1152)
                                             : (d > -21'sd160 && d < 21'sd160));
    end endgenerate

    // Each lane has its own outline hue. Bright centres take priority at joins.
    always @* begin
        rgb=0;
        if (in_arena) begin
            if (|rim[7:0]) rgb=12'hb15;
            if (|rim[15:8]) rgb=12'h326;
            if (|glow[7:0]) rgb=12'hf65;
            if (|glow[15:8]) rgb=12'h38f;
            if (|core[7:0]) rgb=12'hff9;
            if (|core[15:8]) rgb=12'h6ff;
        end
    end
endmodule
