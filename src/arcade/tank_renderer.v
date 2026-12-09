// CPU-authored object registers. One pixel per clock at 25.2 MHz.
// Common location: x[9:0], y[18:10]. Empty icons return transparent black.
// v[0..1] heading[24:19], shield[25], out[26], charging[27], age[31:28].
// v[2..11] dot visible[19], v[12..15] pickup type[21:19].
// v[16..19] marker visible[19], burst[20], burst age[24:21].
// v[32..59] pairs of 20-bit left/top edge masks for each of 14 grid lines.
module tank_renderer(
    input wire [9:0] x, y,
    input wire [2047:0] data,
    output reg [11:0] rgb,
    output wire avatar_pixel
);
    localparam [11:0] PAPER = 12'heed, INK = 12'h334;
    // Origin offset by two pixels for a 4-pixel stroke on the CPU's grid.
    // Pick a single bit per row and orientation before selecting the row.
    wire [9:0] gx = x - 10'd14, gy = y - 10'd46;
    wire [15:0] vert, horiz;
    genvar n;
    generate for (n=0; n<14; n=n+1) begin : rows
        wire [19:0] left_mask = data[1024+64*n +: 20];
        wire [19:0] top_mask  = data[1056+64*n +: 20];
        wire [19:0] extended = top_mask | (gx[4:2]==0 ? {top_mask[18:0],1'b0} : 20'd0);
        assign vert[n] = left_mask[gx[9:5]];
        assign horiz[n] = extended[gx[9:5]];
    end endgenerate
    assign vert[15:14] = 2'b0;
    assign horiz[15:14] = 2'b0;
    wire [15:0] v_cap = vert | (gy[4:2]==0 ? {vert[14:0],1'b0} : 16'd0);
    wire wall = gx<612 && gy<420 &&
        ((gx[4:2]==0 && v_cap[gy[8:5]]) || (gy[4:2]==0 && horiz[gy[8:5]]));

    // Q6 unit circle, positive screen y goes down. Derive sine by a quarter turn.
    function signed [7:0] cosine;
        input [5:0] angle;
        begin
            case (angle)
              6'd0: cosine = 8'sd64;
              6'd1: cosine = 8'sd64;
              6'd2: cosine = 8'sd63;
              6'd3: cosine = 8'sd61;
              6'd4: cosine = 8'sd59;
              6'd5: cosine = 8'sd56;
              6'd6: cosine = 8'sd53;
              6'd7: cosine = 8'sd49;
              6'd8: cosine = 8'sd45;
              6'd9: cosine = 8'sd41;
              6'd10: cosine = 8'sd36;
              6'd11: cosine = 8'sd30;
              6'd12: cosine = 8'sd24;
              6'd13: cosine = 8'sd19;
              6'd14: cosine = 8'sd12;
              6'd15: cosine = 8'sd6;
              6'd16: cosine = 8'sd0;
              6'd17: cosine = -8'sd6;
              6'd18: cosine = -8'sd12;
              6'd19: cosine = -8'sd19;
              6'd20: cosine = -8'sd24;
              6'd21: cosine = -8'sd30;
              6'd22: cosine = -8'sd36;
              6'd23: cosine = -8'sd41;
              6'd24: cosine = -8'sd45;
              6'd25: cosine = -8'sd49;
              6'd26: cosine = -8'sd53;
              6'd27: cosine = -8'sd56;
              6'd28: cosine = -8'sd59;
              6'd29: cosine = -8'sd61;
              6'd30: cosine = -8'sd63;
              6'd31: cosine = -8'sd64;
              6'd32: cosine = -8'sd64;
              6'd33: cosine = -8'sd64;
              6'd34: cosine = -8'sd63;
              6'd35: cosine = -8'sd61;
              6'd36: cosine = -8'sd59;
              6'd37: cosine = -8'sd56;
              6'd38: cosine = -8'sd53;
              6'd39: cosine = -8'sd49;
              6'd40: cosine = -8'sd45;
              6'd41: cosine = -8'sd41;
              6'd42: cosine = -8'sd36;
              6'd43: cosine = -8'sd30;
              6'd44: cosine = -8'sd24;
              6'd45: cosine = -8'sd19;
              6'd46: cosine = -8'sd12;
              6'd47: cosine = -8'sd6;
              6'd48: cosine = 8'sd0;
              6'd49: cosine = 8'sd6;
              6'd50: cosine = 8'sd12;
              6'd51: cosine = 8'sd19;
              6'd52: cosine = 8'sd24;
              6'd53: cosine = 8'sd30;
              6'd54: cosine = 8'sd36;
              6'd55: cosine = 8'sd41;
              6'd56: cosine = 8'sd45;
              6'd57: cosine = 8'sd49;
              6'd58: cosine = 8'sd53;
              6'd59: cosine = 8'sd56;
              6'd60: cosine = 8'sd59;
              6'd61: cosine = 8'sd61;
              6'd62: cosine = 8'sd63;
              6'd63: cosine = 8'sd64;
              default: cosine = 0;
            endcase
        end
    endfunction

    // One 22x22 sprite, inverse sampled about its half-pixel centre.
    function [2:0] pose;
        input [4:0] u, v;
        reg [65:0] line;
        begin
            case (v)
              5'd1: line = 66'h00049249249249000;  // ...DDDDDDDDDDDDDDD....
              5'd2: line = 66'h00293493493492200;  // ..DttTtttTtttTttttD...
              5'd3: line = 66'h002db6db6db6db200;  // ..DTTTTTTTTTTTTTTTD...
              5'd4: line = 66'h00292492492492200;  // ..DtttttttttttttttD...
              5'd5: line = 66'h00049249249249000;  // ...DDDDDDDDDDDDDDD....
              5'd6: line = 66'h0006492124c921000;  // ...DCCCCCDDDDCCCCD....
              5'd7: line = 66'h0006484db69321000;  // ...DCCCDDLLLLDDCCD....
              5'd8: line = 66'h0006432db6d261000;  // ...DCCDCLLLLLLDDCD....
              5'd9: line = 66'h0006432d924249249;  // ...DCCDCLLCCCCDDDDDDDD
              5'd10: line = 66'h000643249248db6d9;  // ...DCCDCCCCCCCCTTTTTTD
              5'd11: line = 66'h000643249248db6d9;  // ...DCCDCCCCCCCCTTTTTTD
              5'd12: line = 66'h00064324924249249;  // ...DCCDCCCCCCCDDDDDDDD
              5'd13: line = 66'h00064324924321000;  // ...DCCDCCCCCCCDCCD....
              5'd14: line = 66'h0006484c921321000;  // ...DCCCDDCCCCDDCCD....
              5'd15: line = 66'h0006492124c921000;  // ...DCCCCCDDDDCCCCD....
              5'd16: line = 66'h00049249249249000;  // ...DDDDDDDDDDDDDDD....
              5'd17: line = 66'h00292492492492200;  // ..DtttttttttttttttD...
              5'd18: line = 66'h002db6db6db6db200;  // ..DTTTTTTTTTTTTTTTD...
              5'd19: line = 66'h00293493493492200;  // ..DttTtttTtttTttttD...
              5'd20: line = 66'h00049249249249000;  // ...DDDDDDDDDDDDDDD....
              default: line = 66'd0;
            endcase
            pose = u < 22 ? line[(21-u)*3 +: 3] : 3'd0;
        end
    endfunction

    // Flash, expanding coloured ring, eight sparks and fading smoke.
    // An octagonal norm avoids a square root on the pixel path.
    function [11:0] burst;
        input [9:0] sx, sy;
        input [18:0] center;
        input [3:0] age;
        reg [9:0] dx,dy,ax,ay;
        reg [5:0] hi,lo,radius;
        reg [6:0] dist8;
        reg [11:0] hot;
        begin
            dx = sx - center[9:0];
            dy = sy - {1'b0,center[18:10]};
            ax = dx[9] ? -dx : dx;
            ay = dy[9] ? -dy : dy;
            hi = ax[5:0] > ay[5:0] ? ax[5:0] : ay[5:0];
            lo = ax[5:0] > ay[5:0] ? ay[5:0] : ax[5:0];
            dist8 = {1'b0,hi} + {2'b00,lo[5:1]};
            radius = age >= 13 ? 42 : 4+age*3;
            hot = age<4 ? 12'hff7 : age<9 ? 12'hf82 : age<12 ? 12'he44 : 12'hba9;
            burst = 0;
            if (ax<=42 && ay<=42 && dist8<=radius && age<14) begin
                if (age<5 && dist8<radius-2) burst = 12'hfff;
                else if (age<10 && dist8+4>=radius) burst = hot;
                else if (dist8+10>=radius && (lo<2 || hi-lo<3)) burst = hot;
                else if (age>=5 && age<12 && dist8<12 && (dx[2]^dy[2])) burst = 12'h987;
            end
        end
    endfunction

    // 22 x 25 soft grey death stamp, with a small clockwise-tilted plus.
    // Both masks are static. Fade only the palette, then hold through age 15.
    function [11:0] stamp;
        input [9:0] dx,dy;
        input [3:0] age;
        reg [9:0] col,scan;
        reg [43:0] row;
        reg [11:0] fill_color, cross_color;
        begin
            col = dx + 10'd11;
            scan = dy + 10'd12;
            case (scan[4:0])
                5'd0: row = {22'h00fe00,22'h000000};  // |      ooooooo         |
                5'd1: row = {22'h03ff80,22'h000000};  // |    ooooooooooo       |
                5'd2: row = {22'h07ffe0,22'h000000};  // |   oooooooooooooo     |
                5'd3: row = {22'h0ffff0,22'h000000};  // |  oooooooooooooooo    |
                5'd4: row = {22'h1ffff8,22'h000000};  // | oooooooooooooooooo   |
                5'd5: row = {22'h1ffff8,22'h000000};  // | oooooooooooooooooo   |
                5'd6: row = {22'h1ffffc,22'h000000};  // | ooooooooooooooooooo  |
                5'd7: row = {22'h3ffffc,22'h000000};  // |oooooooooooooooooooo  |
                5'd8: row = {22'h3ffffe,22'h000600};  // |ooooooooooo++oooooooo |
                5'd9: row = {22'h3ffffe,22'h000600};  // |ooooooooooo++oooooooo |
                5'd10: row = {22'h3fffff,22'h000400};  // |ooooooooooo+oooooooooo|
                5'd11: row = {22'h3fffff,22'h00f400};  // |oooooo++++o+oooooooooo|
                5'd12: row = {22'h3fffff,22'h003f00};  // |oooooooo++++++oooooooo|
                5'd13: row = {22'h3fffff,22'h000bc0};  // |oooooooooo+o++++oooooo|
                5'd14: row = {22'h3fffff,22'h000800};  // |oooooooooo+ooooooooooo|
                5'd15: row = {22'h1fffff,22'h001800};  // | oooooooo++ooooooooooo|
                5'd16: row = {22'h1fffff,22'h001800};  // | oooooooo++ooooooooooo|
                5'd17: row = {22'h0fffff,22'h000000};  // |  oooooooooooooooooooo|
                5'd18: row = {22'h0ffffe,22'h000000};  // |  ooooooooooooooooooo |
                5'd19: row = {22'h07fffe,22'h000000};  // |   oooooooooooooooooo |
                5'd20: row = {22'h07fffe,22'h000000};  // |   oooooooooooooooooo |
                5'd21: row = {22'h03fffc,22'h000000};  // |    oooooooooooooooo  |
                5'd22: row = {22'h01fff8,22'h000000};  // |     oooooooooooooo   |
                5'd23: row = {22'h007ff0,22'h000000};  // |       ooooooooooo    |
                5'd24: row = {22'h001fc0,22'h000000};  // |         ooooooo      |
                default: row = 0;
            endcase
            case (age)
              0: begin fill_color=12'heed; cross_color=12'hddd; end
              1: begin fill_color=12'hddd; cross_color=12'hccc; end
              2: begin fill_color=12'hddd; cross_color=12'hbbb; end
              3: begin fill_color=12'hccc; cross_color=12'haaa; end
              default: begin fill_color=12'hccc; cross_color=12'h999; end
            endcase
            stamp=0;
            if (col<22 && scan<25 && row[43-col[4:0]])
                stamp=row[21-col[4:0]] ? cross_color : fill_color;
        end
    endfunction

    function [11:0] avatar;
        input [9:0] sx, sy;
        input [31:0] player;
        input blue, on_wall;
        reg [9:0] dx, dy;
        reg signed [5:0] px,py;
        reg signed [7:0] c,s;
        reg signed [13:0] ru,rv;
        reg [5:0] u,v;
        reg [2:0] texel;
        reg [10:0] label_bits;
        reg [9:0] label_x,label_y;
        begin
            dx = sx - player[9:0];
            dy = sy - {1'b0,player[18:10]};
            px = {dx[4:0],1'b1};
            py = {dy[4:0],1'b1};
            c = cosine(player[24:19]);
            s = cosine(player[24:19]-6'd16);
            ru = px*c + py*s;
            rv = py*c - px*s;
            u = ru[12:7] + 6'd11;
            v = rv[12:7] + 6'd11;
            texel = (u[5] || v[5]) ? 0 : pose(u[4:0],v[4:0]);
            avatar = 0;
            if (dx+10'd16<10'd32 && dy+10'd16<10'd32) begin
                case (texel)
                  1: avatar = 12'h223;
                  2: avatar = 12'h445;
                  3: avatar = 12'h99b;
                  4: avatar = blue ? 12'h38e : 12'hf82;
                  5: avatar = blue ? 12'h9df : 12'hfd9;
                  default: avatar = 0;
                endcase
                if (player[25] && (((dx==13 || dx==-10'd14) && dy+10'd9<10'd18) ||
                                    ((dy==13 || dy==-10'd14) && dx+10'd9<10'd18)))
                    avatar = 12'h0a9;
                if (player[27] && ((dx+10'd2<10'd4 && dy+10'd5<10'd10) ||
                                   (dy+10'd2<10'd4 && dx+10'd5<10'd10))) avatar = 12'hff5;
            end
            label_x = dx + 10'd5;
            label_y = dy + 10'd24;
            case (label_y)
              0: label_bits = {6'b111100,blue ? 5'b01110 : 5'b00100};
              1: label_bits = {6'b100010,blue ? 5'b10001 : 5'b01100};
              2: label_bits = {6'b100010,blue ? 5'b00001 : 5'b00100};
              3: label_bits = {6'b111100,blue ? 5'b00110 : 5'b00100};
              4: label_bits = {6'b100000,blue ? 5'b01000 : 5'b00100};
              5: label_bits = {6'b100000,blue ? 5'b10000 : 5'b00100};
              6: label_bits = {6'b100000,5'b11111};
              default: label_bits = 0;
            endcase
            // Small paper-coloured nameplate stays legible across a wall.
            if (label_x+10'd2 < 10'd15 && label_y+10'd1 < 10'd9) avatar = PAPER;
            if (label_x < 11 && label_bits[10-label_x[3:0]])
                avatar = blue ? 12'h147 : 12'h932;
            if (player[26]) avatar = on_wall ? 0 : stamp(dx,dy,player[31:28]);
        end
    endfunction
    function bead;
        input [9:0] sx, sy;
        input [19:0] item;
        reg [9:0] bx, by;
        begin
            bx = sx - item[9:0] + 10'd2;
            by = sy - {1'b0,item[18:10]} + 10'd2;
            bead = item[19] && bx < 5 && by < 5 &&
                   ((bx!=0 && bx!=4) || (by!=0 && by!=4));
        end
    endfunction

    // The four pickup badges share a clipped paper square and 9x9 glyphs.
    function [11:0] pickup;
        input [9:0] sx,sy;
        input [21:0] item;
        reg [9:0] ix,iy;
        reg [11:0] pen;
        reg [80:0] glyph;
        begin
            ix=sx-item[9:0]+10'd8;
            iy=sy-{1'b0,item[18:10]}+10'd8;
            case (item[21:19])
                1: begin
                    pen=12'h098;
                    glyph={9'b000111000,9'b000111000,9'b000111000,
                           9'b111111111,9'b111111111,9'b111111111,
                           9'b000111000,9'b000111000,9'b000111000};
                end
                2: begin
                    pen=12'he36;
                    glyph={9'b000010000,9'b010010010,9'b001111100,
                           9'b001101100,9'b111111111,9'b001111100,
                           9'b001111100,9'b010010010,9'b000010000};
                end
                3: begin
                    pen=12'hf70;
                    glyph={9'b000001110,9'b000011100,9'b000111000,
                           9'b001110000,9'b011111110,9'b000011100,
                           9'b000111000,9'b001110000,9'b011100000};
                end
                4: begin
                    pen=12'h85e;
                    glyph={9'b000000011,9'b000000111,9'b000001110,
                           9'b000011100,9'b000111000,9'b001101100,
                           9'b011000110,9'b110000011,9'b100000001};
                end
                default: begin pen=0; glyph=0; end
            endcase
            pickup=0;
            if (pen!=0 && ix<=16 && iy<=16) begin
                pickup=12'hfff;
                if (ix<2 || ix>14 || iy<2 || iy>14)
                    pickup=(ix==0 || ix==16) && (iy==0 || iy==16) ? 0 : pen;
                else if (ix>=4 && ix<=12 && iy>=4 && iy<=12 &&
                         glyph[(12-iy)*9+(12-ix)]) pickup=pen;
            end
        end
    endfunction
    function [11:0] marker;
        input [9:0] sx,sy;
        input [24:0] item;
        reg [9:0] ix,iy;
        begin
            ix=sx-item[9:0]+10'd5;
            iy=sy-{1'b0,item[18:10]}+10'd5;
            marker=0;
            if (item[19] && ix<=10 && iy<=10) begin
                if ((ix>1 && ix<9 && iy>1 && iy<9) || ix==5 || iy==5 ||
                    ix==iy || ix+iy==10) marker=12'h423;
                if (ix>3 && ix<7 && iy>3 && iy<7) marker=12'hf35;
            end
            if (item[20]) marker=burst(sx,sy,item[18:0],item[24:21]);
        end
    endfunction

    wire [11:0] p1 = avatar(x,y,data[31:0],1'b0,wall);
    wire [11:0] p2 = avatar(x,y,data[63:32],1'b1,wall);
    assign avatar_pixel = (p1!=0) || (p2!=0);
    wire [9:0] dots;
    wire [11:0] badges[0:3];
    wire [11:0] marks[0:3];
    generate for(n=0;n<10;n=n+1) begin : g_dots
        assign dots[n] = bead(x,y,data[64+32*n +: 20]);
    end
    for(n=0;n<4;n=n+1) begin : g_pickups
        assign badges[n] = pickup(x,y,data[384+32*n +: 22]);
        assign marks[n] = marker(x,y,data[512+32*n +: 25]);
    end endgenerate
    integer i;
    always @* begin
        rgb = wall ? INK : PAPER;
        for (i=0;i<4;i=i+1) begin
            if (badges[i]!=0) rgb=badges[i];
            if (marks[i]!=0) rgb=marks[i];
        end
        if (p1!=0) rgb=p1;
        if (p2!=0) rgb=p2;
        if (|dots) rgb=12'h112;
    end
endmodule
