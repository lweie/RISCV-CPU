// 640x480 at 60 Hz. Screen RAM is 40x30 words (colour index, ASCII).
// Firmware begins updates at y=482. One registered text lookup, then RGB
// and sync are sampled together to keep the two game renderers aligned.
module arcade_video (
    input wire clk, reset, ctrl_write, text_write,
    input wire [31:0] addr, wdata,
    output reg [31:0] frame_no,
    output reg [11:0] rgb, output reg hs, vs
);
    reg [9:0] h,v,x,y;
    reg [31:0] view;
    // A complete arena consists of 64 scene words and two 24-word strips
    // of line segments. Publish the previous tick at the start of blanking,
    // so even a slow map rebuild cannot tear a wall or skip a one-tick flash.
    reg [3583:0] objects;
    reg [3583:0] front;
    reg [31:0] front_view;
    reg ready;
    // 0 menu, 1 tanks, 2 cards, 3 benchmark, 4 loader, 5 match result, 7 blank.
    wire [2:0] mode = front_view[2:0];
    wire banner = front_view[8];
    wire [1:0] choice = front_view[5:4];
    integer word_id;
    always @(posedge clk) begin
        if (reset) begin
            h <= 0; v <= 0; frame_no <= 0; view <= 7; objects <= 0;
            front_view <= 7; front <= 0; ready <= 0;
        end else begin
            if (h == 799) begin
                h <= 0;
                v <= v == 524 ? 0 : v + 1'b1;
                if (v == 481) frame_no <= frame_no + 1'b1;
                if (v == 479) begin
                    if (ready) begin
                        front <= objects;
                        front_view <= view;
                        ready <= 0;
                    end
                end
            end else h <= h + 1'b1;
            if (ctrl_write) begin
                if (addr[11:0] == 0) begin view <= wdata; ready <= 1; end
                for (word_id=0; word_id<112; word_id=word_id+1)
                    if (addr[11:0] == 64+4*word_id) begin
                        objects[word_id*32 +: 32] <= wdata;
                        ready <= 0;
                    end
            end
        end
    end

    wire menu = mode == 0;
    wire game = mode == 1 || mode == 2;
    wire lab = mode == 3;
    wire result_page = mode == 5;
    wire wide_row = !game && v[9:5] == 2;
    // BENCHMARK occupies nine wide cells, PIPELINE eight, both start at 6.
    wire odd_title = menu || mode == 4 || (lab && !front_view[9]);
    // Centre the nine-character runner-up label in its half of row 16.
    wire offset_label = result_page && v[9:4]==16 && ((h>=320)!=front_view[9]);
    wire [9:0] text_x = wide_row && odd_title ? h + 16 : offset_label ? h + 8 : h;
    wire [9:0] text_y = mode == 1 && v >= 8 && v < 24 ? v - 8 : v;
    wire [5:0] cx = wide_row ? {1'b0,text_x[9:5]} : text_x[9:4];
    wire [4:0] cy = wide_row ? 5'd4 : text_y[8:4];
    wire [10:0] index = cy * 11'd40 + cx;
    (* ram_style = "block" *) reg [11:0] text_ram [0:1199];
    (* ram_style = "block" *) reg [11:0] display_text [0:1199];
    // Transfer the completed HUD in the first 1,201 clocks of blanking.
    // The CPU is notified only after this snapshot, before the next tick.
    wire [10:0] copy_index = v==480 ? h : 11'd800+h;
    reg [10:0] copy_addr;
    reg [11:0] copy_data;
    reg copying, copy_write;
    always @(posedge clk) begin
        if (reset) copying <= 0;
        else if (v==479 && h==799) copying <= ready;
        else if (v==481 && h==399) copying <= 0;
        copy_write <= !reset && copying;
        copy_addr <= copy_index;
        copy_data <= text_ram[copy_index];
    end
    reg [11:0] glyph;
    reg wide;
    reg [2:0] gx,gy;
    always @(posedge clk) begin
        if (text_write && addr[16:2] < 1200) text_ram[addr[12:2]] <= wdata[11:0];
        if (copy_write) display_text[copy_addr] <= copy_data;
        glyph <= display_text[index];
        x <= h; y <= v; wide <= wide_row;
        gx <= (wide_row ? text_x[4:2] : text_x[3:1]) - 1'b1;
        gy <= wide_row ? v[4:2] : text_y[3:1];
    end
    wire ink;
    font5x7 font(.ascii(glyph[7:0]), .col(gx), .row(gy), .pixel_on(ink));
    reg [11:0] pen;
    always @* begin
        case (glyph[11:8])
            1: pen = 12'h5fe;
            2: pen = 12'hfb5;
            3: pen = 12'hf79;
            4: pen = 12'h9ae;
            5: pen = 12'h123;
            6: pen = 12'h8fa;
            7: pen = 12'h6cf;
            default: pen = 12'hffe;
        endcase
    end
    wire [11:0] tanks, cards, beams;
    wire avatar_pixel, laser_pixel;
    tank_renderer arena(.x(x), .y(y), .data(front[2047:0]), .rgb(tanks), .avatar_pixel(avatar_pixel));
    tank_beams rays(.x(x), .y(y), .data(front[3583:2048]), .rgb(beams), .laser_pixel(laser_pixel));
    // Keep both players visible under the wide LASER, including shield and out animations.
    wire show_beam = beams != 0 && !(laser_pixel && avatar_pixel);
    card_renderer spire(.x(x), .y(y), .data(front[511:0]), .rgb(cards));

    // Synthwave skyline, steps and sea. The CRT title uses double-size cells.
    wire [9:0] center = x < 320 ? 319-x : x-320;
    wire [9:0] row_y = 10'd160 + choice * 10'd48;
    wire [9:0] edge_y = y < row_y+8 ? row_y+7-y : y-row_y-8;
    wire [9:0] u = center + {6'd0,frame_no[6:3]};
    wire [5:0] ridge = u[6] ? ~u[5:0] : u[5:0];
    wire [5:0] ridge2 = center[5] ? ~{center[4:0],1'b0} : {center[4:0],1'b0};
    wire [7:0] sparkle = {x[8:3],x[9:8]} ^ {y[5:0],y[7:6]};
    wire star = sparkle == 8'h39 && x[2:1]==0 && y[0]==0 && x[5:4]==y[5:4];
    wire [9:0] sea = y - 384;
    wire [9:0] ray = center + (sea >> 1);
    // Benchmark bars use 14 of each cell's 16 pixels, with a two-pixel gap.
    wire bar_cell = lab && y>=144 && y<384 && (glyph[7:0]=="#" || glyph[7:0]=="=");
    wire bar_pixel = x[3:0]<14 && y[3:0]>=2 && y[3:0]<12;
    wire [11:0] bar_track = {1'b0,pen[11:9],1'b0,pen[7:5],1'b0,pen[3:1]};

    // Match result. Both scores arrive in the same frame as the winner flag.
    // Mirror the card outlines around the centre but keep the digits upright.
    wire right_side = x>=320;
    wire winning_side = right_side==front_view[9];
    wire [9:0] local_x = right_side ? x-10'd320 : x;
    wire [9:0] from_mid = local_x<160 ? 10'd159-local_x : local_x-10'd160;
    wire [11:0] team_color = right_side ? 12'h6cf : 12'hfb5;
    wire [11:0] team_shadow = right_side ? 12'h248 : 12'h743;
    wire [1:0] points = right_side ? front_view[19:18] : front_view[17:16];
    wire [9:0] score_x = local_x-10'd140, score_y = y-10'd180;
    wire [9:0] drop_x = local_x-10'd144, drop_y = y-10'd184;
    wire score_ink, drop_ink;
    font5x7 score_font(.ascii({6'b001100,points}), .col(score_x[5:3]),
                        .row(score_y[5:3]), .pixel_on(score_ink));
    font5x7 score_shadow(.ascii({6'b001100,points}), .col(drop_x[5:3]),
                          .row(drop_y[5:3]), .pixel_on(drop_ink));
    wire score_card = y>=112 && y<288 && from_mid<128 &&
                      (from_mid<120 || (y>=120 && y<280));
    wire card_edge = from_mid>=125 || y<115 || y>=285 ||
                     (from_mid>=117 && (y<123 || y>=277));
    wire [9:0] crown_x = local_x-10'd148, crown_y = y-10'd102;
    reg [11:0] crown_row;
    always @* begin
        case (crown_y[3:1])
            0: crown_row = 12'b000001100000;
            1: crown_row = 12'b100011110001;
            2: crown_row = 12'b110011110011;
            3: crown_row = 12'b111111111111;
            4: crown_row = 12'b011111111110;
            5: crown_row = 12'b011111111110;
            7: crown_row = 12'b011111111110;
            default: crown_row = 0;
        endcase
    end
    wire crown = crown_x<24 && crown_y<16 && crown_row[11-crown_x[4:1]];
    // Symmetric arcade glints, outside the name, score and result text.
    wire glints = ((from_mid>=76 && from_mid<80) && y>=168 && y<180) ||
                  ((from_mid>=72 && from_mid<84) && y>=172 && y<176) ||
                  ((from_mid>=96 && from_mid<100) && y>=216 && y<220) ||
                  ((from_mid>=60 && from_mid<64) && y>=232 && y<236);
    reg [11:0] color;
    always @* begin
        color = 12'h112;
        if (!game) begin
            color = y < 112 ? 12'h113 : 12'h124;
            if (star) color = frame_no[5] ^ x[6] ? 12'h79c : 12'h568;
            if (y >= 63 && y < 94 && center > 214 && center < 274 &&
                (y[2:0] < 3) && center < 274 - (y-63))
                color = y<73 ? 12'h5fe : y<81 ? 12'h99f : 12'hf79;
            if (menu) begin
                if (y >= 144 && y < 336 && center < 228) color = 12'h214;
                if (y > 330 && y < 384) begin
                    color = 12'h425;
                    if (center < 62 && center + ((384-y)>>1) < 62 && y[2:0] < 6)
                        color = (y < 354) ? 12'hfb5 : 12'hf87;
                    if (y >= 377-(ridge>>1) && center > 40) color = 12'h637;
                    if (y >= 383-(ridge2>>2) && center > 72) color = 12'h225;
                end
                if (y >= 384) begin
                    color = 12'h113;
                    if (sea==0 || sea==5 || sea==14 || sea==29 || sea==52 ||
                        sea==86 || ray[5:0]==0) color = 12'h336;
                    if (sea==0) color = 12'hf79;
                end
                if (edge_y < 19 && center < 222 && (edge_y < 15 || center < 218))
                    color = 12'h5fe;
                if (edge_y < 9 && center > 190 && center + edge_y < 205)
                    color = 12'h123;
            end else if (result_page) begin
                if (score_card) begin
                    color = winning_side ? (right_side ? 12'h135 : 12'h323) : 12'h113;
                    if (card_edge) color = winning_side ? team_color : 12'h457;
                    if (y>=155 && y<157 && from_mid<92)
                        color = winning_side ? team_shadow : 12'h335;
                    if (drop_x<40 && drop_y<56 && drop_ink) color = team_shadow;
                    if (score_x<40 && score_y<56 && score_ink) color = team_color;
                    if (winning_side && glints) color = team_color;
                end
                if (winning_side && crown) color = 12'hfd5;
                if (center<288 && y>=306 && y<382) color = 12'h113;
                if (center<288 && (y==306 || y==381)) color = 12'h357;
                if (y>=400) color = 12'h113;
                if (y>=400 && y<402 && center<288) color = 12'h336;
            end else if (lab) begin
                // Leave columns 2..37 and all of text rows 9..23 clear.
                if (y>=104 && center<296) color = 12'h124;
                if (y>=136 && y<392 && center<296) color = 12'h113;
                if ((y==135 || y==392) && center<296) color = 12'h357;
                if ((y==135 || y==136 || y==391 || y==392) &&
                    center>=264 && center<296) color = 12'h5de;
                if (y>=402) color = 12'h113;
                if (y>=402 && y<404 && center<296) color = 12'h336;
            end else if (y >= 140 && y < 390 && center < 282)
                color = 12'h113;
            if (bar_cell) begin
                if (bar_pixel) color = glyph[7:0]=="#" ? pen : bar_track;
            end else if (ink) color = wide && y[4] ? 12'h6ef : pen;
        end else begin
            color = mode == 1 ? (show_beam ? beams : tanks) : cards;
            if (mode == 1 && y < 32)
                color = y>=8 && y<24 && ink ? pen : 12'h123;
            if (banner && y >= 208 && y < 272 && center < 226)
                color = y<211 || y>=269 ? 12'h5fe : ink ? pen : 12'h113;
        end
    end
    always @(posedge clk) begin
        rgb <= (reset || mode==7 || x>=640 || y>=480) ? 0 : color;
        hs <= reset || !(x>=656 && x<752);
        vs <= reset || !(y>=490 && y<492);
    end
endmodule
