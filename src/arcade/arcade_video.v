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
    // 0 menu, 1 tanks, 2 cards, 3 benchmark, 4 loader, 7 blank.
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
    wire wide_row = !game && v[9:5] == 2;
    wire [9:0] text_x = wide_row && (menu || mode == 4) ? h + 16 : h;
    wire [9:0] text_y = mode == 1 && v >= 8 && v < 24 ? v - 8 : v;
    wire [5:0] cx = wide_row ? {1'b0,text_x[9:5]} : h[9:4];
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
        gx <= (wide_row ? text_x[4:2] : h[3:1]) - 1'b1;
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
    tank_renderer arena(.x(x), .y(y), .data(front[2047:0]), .rgb(tanks));
    tank_beams rays(.x(x), .y(y), .data(front[3583:2048]), .rgb(beams));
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
            end else if (y >= 140 && y < 390 && center < 282)
                color = 12'h113;
            if (ink) color = wide && y[4] ? 12'h6ef : pen;
        end else begin
            color = mode == 1 ? (beams != 0 ? beams : tanks) : cards;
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
