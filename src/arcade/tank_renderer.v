// Combinational RGB444 layer for the 2-player maze. The CPU owns all rules.
// Two poses, quarter-turns and palette swaps cover all eight headings.
// v[0..1]: x[9:0], y[18:10], heading[21:19], out[22], shield[23].
// v[2..7]: x[9:0], y[18:10], visible[19]. v[8] uses the same format.
module tank_renderer(
    input wire [9:0] x, y,
    input wire [511:0] data,
    output reg [11:0] rgb
);
    localparam [11:0] PAPER = 12'heed, INK = 12'h334;
    // Left and top edges of the 19 x 13 cells, including right/bottom border.
    // Row masks match tanks.c. sim/test_tank.c and tb_tank_renderer.sv check them.
    function [39:0] walls;
        input [3:0] row;
        begin
            case (row)
              4'd0 : walls = {20'h82101, 20'h7ffff};
              4'd1 : walls = {20'haa631, 20'h00e13};
              4'd2 : walls = {20'ha8203, 20'h0c1ec};
              4'd3 : walls = {20'haa247, 20'h41004};
              4'd4 : walls = {20'h82d7b, 20'h00e50};
              4'd5 : walls = {20'h880a9, 20'h60002};
              4'd6 : walls = {20'h950a9, 20'h083c0};
              4'd7 : walls = {20'h95011, 20'h01e08};
              4'd8 : walls = {20'hdeb41, 20'h20003};
              4'd9 : walls = {20'he2455, 20'h05380};
              4'd10: walls = {20'hc0415, 20'h10041};
              4'd11: walls = {20'h8c655, 20'h1bc18};
              4'd12: walls = {20'h80841, 20'h64380};
              4'd13: walls = {20'h00000, 20'h7ffff};
              default: walls = 40'd0;
            endcase
        end
    endfunction
    // Shift the origin by two pixels so each wall straddles its grid line.
    wire [9:0] gx = x - 10'd14, gy = y - 10'd46;
    wire [39:0] edges = walls(gy[8:5]);
    wire [39:0] prev_edges = walls(gy[8:5] - 1'b1);
    wire [19:0] vertical = edges[39:20] | ((gy[4:2]==0) ? prev_edges[39:20] : 20'd0);
    wire [19:0] horizontal = edges[19:0] | ((gx[4:2]==0) ? {edges[18:0],1'b0} : 20'd0);
    wire wall = gx < 612 && gy < 420 &&
                ((gx[4:2]==0 && vertical[gx[9:5]]) || (gy[4:2]==0 && horizontal[gx[9:5]]));

    // Three bits per pixel, transparent, outline, two greys, paint, highlight.
    function [2:0] pose;
        input diagonal;
        input [4:0] u, v;
        reg [65:0] line;
        begin
            case ({diagonal,v})
              6'd1: line = 66'h00049249249249000;  // ...DDDDDDDDDDDDDDD....
              6'd2: line = 66'h00293493493492200;  // ..DttTtttTtttTttttD...
              6'd3: line = 66'h002db6db6db6db200;  // ..DTTTTTTTTTTTTTTTD...
              6'd4: line = 66'h00292492492492200;  // ..DtttttttttttttttD...
              6'd5: line = 66'h00049249249249000;  // ...DDDDDDDDDDDDDDD....
              6'd6: line = 66'h0006492124c921000;  // ...DCCCCCDDDDCCCCD....
              6'd7: line = 66'h0006484db69321000;  // ...DCCCDDLLLLDDCCD....
              6'd8: line = 66'h0006432db6d261000;  // ...DCCDCLLLLLLDDCD....
              6'd9: line = 66'h0006432d924249249;  // ...DCCDCLLCCCCDDDDDDDD
              6'd10: line = 66'h000643249248db6d9;  // ...DCCDCCCCCCCCTTTTTTD
              6'd11: line = 66'h000643249248db6d9;  // ...DCCDCCCCCCCCTTTTTTD
              6'd12: line = 66'h00064324924249249;  // ...DCCDCCCCCCCDDDDDDDD
              6'd13: line = 66'h00064324924321000;  // ...DCCDCCCCCCCDCCD....
              6'd14: line = 66'h0006484c921321000;  // ...DCCCDDCCCCDDCCD....
              6'd15: line = 66'h0006492124c921000;  // ...DCCCCCDDDDCCCCD....
              6'd16: line = 66'h00049249249249000;  // ...DDDDDDDDDDDDDDD....
              6'd17: line = 66'h00292492492492200;  // ..DtttttttttttttttD...
              6'd18: line = 66'h002db6db6db6db200;  // ..DTTTTTTTTTTTTTTTD...
              6'd19: line = 66'h00293493493492200;  // ..DttTtttTtttTttttD...
              6'd20: line = 66'h00049249249249000;  // ...DDDDDDDDDDDDDDD....
              6'd32: line = 66'h000000016d1200000;  // .........DTTtDD.......
              6'd33: line = 66'h000000014da240000;  // .........DtTTtDD......
              6'd34: line = 66'h0000000929b448000;  // ........DDDtTTtDD.....
              6'd35: line = 66'h0000004c853689000;  // .......DDCCDtTTtDD....
              6'd36: line = 66'h0000026490a6d1200;  // ......DDCCCCDtTTtDD...
              6'd37: line = 66'h000013219214da240;  // .....DDCCDCCCDtTTtDD..
              6'd38: line = 66'h0000990986129b648;  // ....DDCCDDCDCDDtTTTDD.
              6'd39: line = 66'h0004c84cb69253689;  // ...DDCCDDCLLLDDDtTTtDD
              6'd40: line = 66'h00264264b6d24a6d1;  // ..DDCCDDCCLLLLDDDtTTtD
              6'd41: line = 66'h0932132492db214da;  // DDDCCDDCCCCCLLLCCDtTTt
              6'd42: line = 66'h1a324924925a64299;  // TtDCCCCCCCCCCLLDCCDtTD
              6'd43: line = 66'h1b464324924a64849;  // TTtDCCDCCCCCCCLDCCCDDD
              6'd44: line = 66'h1368c92492424c200;  // tTTtDCCCCCCCCCDDDCD...
              6'd45: line = 66'h0a6d1264924661000;  // DtTTtDDDCCCCCCTDCD....
              6'd46: line = 66'h094da24c90b6c8000;  // DDtTTtDDDCCCDTTTD.....
              6'd47: line = 66'h0129b44c2616d9000;  // .DDtTTtDDCDDCDTTTD....
              6'd48: line = 66'h0025368c9242db200;  // ..DDtTTtDCCCCCDTTTD...
              6'd49: line = 66'h0004a6d192105b640;  // ...DDtTTtDCCCD.DTTTD..
              6'd50: line = 66'h000096da30800b200;  // ....DDTTTtDCD...DTD...
              6'd51: line = 66'h0000129b440001000;  // .....DDtTTtD.....D....
              6'd52: line = 66'h00000253640000000;  // ......DDtTTD..........
              6'd53: line = 66'h0000004a240000000;  // .......DDtDD..........
              default: line = 66'd0;
            endcase
            pose = u < 22 ? line[(21-u)*3 +: 3] : 3'd0;
        end
    endfunction

    // Compact P1/P2 nameplates. A returning 0 means transparent.
    function [11:0] avatar;
        input [9:0] sx, sy;
        input [23:0] player;
        input blue;
        reg [9:0] dx, dy;
        reg [4:0] u, v;
        reg [2:0] texel;
        reg [10:0] label_bits;
        reg [9:0] label_x, label_y;
        begin
            dx = sx - player[9:0];
            dy = sy - {1'b0,player[18:10]};
            case (player[21:20])
              0: begin u = dx[4:0];  v = dy[4:0];  end
              1: begin u = dy[4:0];  v = ~dx[4:0]; end
              2: begin u = ~dx[4:0]; v = ~dy[4:0]; end
              default: begin u = ~dy[4:0]; v = dx[4:0]; end
            endcase
            texel = pose(player[19], u+5'd11, v+5'd11);
            avatar = 0;
            if ((dx+10'd16)<10'd32 && (dy+10'd16)<10'd32) begin
                case (texel)
                  1: avatar = 12'h223;
                  2: avatar = 12'h445;
                  3: avatar = 12'h99b;
                  4: avatar = player[22] ? 12'h999 : (blue ? 12'h38e : 12'hf82);
                  5: avatar = blue ? 12'h9df : 12'hfd9;
                  default: avatar = 0;
                endcase
                if (player[23] && (((dx==13 || dx==-10'd14) && dy+10'd9<10'd18) ||
                                  ((dy==13 || dy==-10'd14) && dx+10'd9<10'd18)))
                    avatar = 12'h0a9;
            end
            label_x = dx + 10'd5;
            label_y = dy + 10'd21;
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
            if (label_x+10'd2 < 15 && label_y+10'd1 < 9) avatar = PAPER;
            if (label_x < 11 && label_bits[10-label_x[3:0]])
                avatar = blue ? 12'h147 : 12'h932;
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
    wire [11:0] p1 = avatar(x,y,data[23:0],1'b0);
    wire [11:0] p2 = avatar(x,y,data[55:32],1'b1);
    wire [5:0] dots;
    genvar n;
    generate for(n=0;n<6;n=n+1) begin : g_dots
        assign dots[n] = bead(x,y,data[64+32*n +: 20]);
    end endgenerate

    wire [9:0] ix = x - data[265:256] + 10'd7;
    wire [9:0] iy = y - {1'b0,data[274:266]} + 10'd7;
    always @* begin
        rgb = wall ? INK : PAPER;
        if (data[275] && ix<15 && iy<15) begin
            if (ix==0 || ix==14 || iy==0 || iy==14 ||
                (ix>=6 && ix<=8 && iy>=3 && iy<=11) ||
                (iy>=6 && iy<=8 && ix>=3 && ix<=11)) rgb = 12'he36;
            else rgb = 12'hfff;
        end
        if (p1!=0) rgb = p1;
        if (p2!=0) rgb = p2;
        if (|dots) rgb = 12'h112;
    end
endmodule
