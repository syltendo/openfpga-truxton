//============================================================================
// demonsworld_stage -- Demon's World Start Stage
// (Syl, 2026-12-26). No Start Loop: the program has no
// stage word, no loop word and no rank progression (the
// ending rewinds the checkpoint unit to 0 and rank is
// DIP-only), so a Loop entry would do nothing.
//
// Program facts (disassembly of Syl's demonwld*.rom,
// 2026-12-26; work RAM at 0xC00000, pcb 8; RAM layout
// identical in all five packaged sets, Set 1 primary,
// Sets 2-5 alternatives, Set 6 not packaged):
//
//  - Ten linear stages, no established stage names, so
//    the menu shows plain numbers 1-10. There is no stage
//    counter: the game is one continuous scroll driven by
//    the checkpoint unit word 0xC00332, a position script
//    table and a spawn script. Scroll init (Set 1 ROM
//    0x1984) validates the unit against a no-respawn
//    bitmap (set bits decrement, exactly what a played
//    death there does), seeks the script/spawn pointers
//    and redraws the backgrounds, so seeding the unit
//    reproduces a played arrival. The attract demo seeds
//    itself the same way from a header table.
//  - Rank 0xC00325 is set once at new game from the
//    Difficulty DIP and never progresses, so a seeded
//    stage has exactly the played difficulty and the
//    chosen Difficulty setting is never touched. Music:
//    only the BGM id store happens at new game; the queue
//    reads the stored id back at spawn and on continue,
//    so substituting the store is the whole music fix.
//  - The TMS32010 DSP is boot protection only (writes to
//    0xE0000A at reset and in the boot check, nothing
//    else), so stage seeding needs no DSP state; the
//    port-B seed below is gated on the DSP being inactive
//    in toaplan_v1, where port B is muxed to its host
//    segment on this board.
//  - New game: the state-4 handler (Set 1 ROM 0xc3a)
//    clears the demo bit and RAM 0xC002E6-0xC0191c (what
//    zeroes the checkpoint unit on Sets 1-2), writes state
//    0xC002E4 = 7 (one player) or 5 (both), the rank, then
//    falls into the state-5 setup: music store #1 at
//    0xC002D8 (ROM 0xd06), weapon long. Sets 3-5 (MOD bit
//    3, dw_345) start mid-map instead: area store #8 at
//    0xC0032E, checkpoint store 0x34 at 0xC00332, music
//    store #6, in that order, before the demo test. The
//    attract writes state 5 from state 3 with the demo
//    bit set and its own header checkpoint; continue and
//    the second player's join (states 6/7, simultaneous
//    2P) never write checkpoint or the music store; the
//    boot RAM test writes only rotating single-bit
//    patterns, never 5 or 7. So arming on the state write
//    of 5/7 with previous state 4 and demo clear is
//    uniquely the real start. While armed, the handler's
//    exact stores are substituted (checkpoint/area/music
//    on Sets 3-5, music on Sets 1-2, whose checkpoint is
//    seeded through port B right after the arm write,
//    long before scroll init reads it); the music-store
//    substitution disarms. Stage 1 arms nothing: original
//    boot, warning, title and attract preserved, and the
//    top level only auto-starts on a Stage change.
//  - Stage tables below are derived from the program's
//    own script music/checkpoint/area events (the program
//    has no stage table to read boundaries from); each
//    boundary is a candidate for Syl's hardware eye.
//============================================================================
module demonsworld_stage(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,          // pcb == Demon's World
    input  wire        is_345,      // Sets 3-5 layout (MOD bit 3)
    input  wire [3:0]  stage,       // stage-1, 0-9
    input  wire        cpu_cen,     // clk_10M pulse
    input  wire        ram_wr,      // RAM write, low byte strobe
    input  wire        ram_word_wr, // RAM write, both strobes
    input  wire [22:0] cpu_a,       // word address, cpu_a[23:1]
    input  wire [15:0] cpu_dout,
    output wire        subst,       // replace this RAM write
    output wire [15:0] subst_data,
    output wire        b_req,       // RAM port-B seed write
    output wire [13:0] b_addr,      // RAM word offset
    output wire [15:0] b_data,
    input  wire        b_ack,       // port-B write taken
    output wire        in_game      // real game, demo excluded
);
    // Word addresses (byte address >> 1).
    localparam [22:0] MUSIC = 23'h60016c;  // 0xC002D8
    localparam [22:0] FLAG  = 23'h600171;  // 0xC002E2
    localparam [22:0] STATE = 23'h600172;  // 0xC002E4
    localparam [22:0] AREA  = 23'h600197;  // 0xC0032E
    localparam [22:0] CHECK = 23'h600199;  // 0xC00332

    wire [3:0] stage_idx = (stage > 4'd9) ? 4'd9 : stage;
    wire active = en && (stage_idx != 4'd0);

    // Candidate stage tables (see header): checkpoint unit
    // and BGM per stage; area only on Sets 3-5, whose play
    // order starts at unit 0x34 and wraps through 0.
    reg [15:0] unit, bgm, area;
    always @* begin
        if (!is_345) begin
            area = 16'd0;
            case (stage_idx)
                4'd0: begin unit = 16'h00; bgm = 16'd1; end
                4'd1: begin unit = 16'h0e; bgm = 16'd2; end
                4'd2: begin unit = 16'h15; bgm = 16'd3; end
                4'd3: begin unit = 16'h1c; bgm = 16'd4; end
                4'd4: begin unit = 16'h29; bgm = 16'd5; end
                4'd5: begin unit = 16'h31; bgm = 16'd6; end
                4'd6: begin unit = 16'h3c; bgm = 16'd7; end
                4'd7: begin unit = 16'h51; bgm = 16'd7; end
                4'd8: begin unit = 16'h70; bgm = 16'd8; end
                default: begin unit = 16'h7e; bgm = 16'd8; end
            endcase
        end else begin
            case (stage_idx)
                4'd0: begin unit = 16'h34; bgm = 16'd6; area = 16'd8; end
                4'd1: begin unit = 16'h3f; bgm = 16'd3; area = 16'd5; end
                4'd2: begin unit = 16'h51; bgm = 16'd7; area = 16'd5; end
                4'd3: begin unit = 16'h70; bgm = 16'd8; area = 16'd1; end
                4'd4: begin unit = 16'h88; bgm = 16'd9; area = 16'd0; end
                4'd5: begin unit = 16'h00; bgm = 16'd1; area = 16'd3; end
                4'd6: begin unit = 16'h0e; bgm = 16'd2; area = 16'd3; end
                4'd7: begin unit = 16'h1c; bgm = 16'd4; area = 16'd2; end
                4'd8: begin unit = 16'h29; bgm = 16'd5; area = 16'd4; end
                default: begin unit = 16'h31; bgm = 16'd1; area = 16'd4; end
            endcase
        end
    end

    reg        demo;
    reg [15:0] state;
    reg        armed;
    reg        seed;   // Sets 1-2 port-B checkpoint seed

    wire flag_wr  = cpu_cen && ram_wr && (cpu_a == FLAG);
    wire state_wr = cpu_cen && ram_word_wr && (cpu_a == STATE);
    wire arm_wr   = active && state_wr && !demo &&
                    state == 16'd4 &&
                    (cpu_dout == 16'd5 || cpu_dout == 16'd7);

    // Handler stores, exact data match while armed.
    wire check_wr = armed && is_345 && ram_word_wr &&
                    cpu_a == CHECK && cpu_dout == 16'h0034;
    wire area_wr  = armed && is_345 && ram_word_wr &&
                    cpu_a == AREA && cpu_dout == 16'h0008;
    wire music_wr = armed && ram_word_wr && cpu_a == MUSIC &&
                    cpu_dout == (is_345 ? 16'd6 : 16'd1);
    assign subst = check_wr || area_wr || music_wr;
    assign subst_data = check_wr ? unit :
                        area_wr  ? area : bgm;

    // Sets 1-2 checkpoint seed through port B (offset of
    // 0xC00332 in the 0xC00000 work RAM).
    assign b_req  = seed;
    assign b_addr = 14'h0199;
    assign b_data = unit;

    assign in_game = en && !demo &&
                     (state == 16'd5 || state == 16'd6 ||
                      state == 16'd7);

    always @(posedge clk) begin
        if (rst) begin
            demo  <= 1'b0;
            state <= 16'd0;
            armed <= 1'b0;
            seed  <= 1'b0;
        end else if (en) begin
            if (flag_wr)
                demo <= cpu_dout[7];
            if (state_wr)
                state <= cpu_dout;
            if (arm_wr) begin
                armed <= 1'b1;
                if (!is_345)
                    seed <= 1'b1;
            end else if (music_wr && cpu_cen) begin
                // Last seeded write in both variants.
                armed <= 1'b0;
            end
            if (seed && b_ack)
                seed <= 1'b0;
        end
    end
endmodule
