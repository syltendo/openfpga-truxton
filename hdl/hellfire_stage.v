//============================================================================
// hellfire_stage -- Hellfire Start Stage / Start Loop
// (Syl, 2026-12-26).
//
// Program facts (disassembly of Syl's hellfire.rom,
// 2026-12-26; work RAM at 0x040000, pcb 3):
//
//  - Six stages, separate loop word: checkpoint 0x042656,
//    stage 0x042658 (0-5, wraps at 6: ROM 0x39d8/0x4cfc),
//    loop 0x04265a (incremented on the wrap and after the
//    ending, ROM 0x39f0/0x4b68). Rank 0x04265e is recomputed
//    by the program itself from loop, stage and checkpoint
//    (ROM 0x3a0c: ((loop*6+stage)*15+checkpoint)>>3 plus the
//    Difficulty DIP base at 0x04265c, capped at 15), and the
//    stage music is queued from the stage word (table ROM
//    0x4616, command stage+0xaa at ROM 0x4cba), so
//    substituting stage and loop at new game gives exactly
//    the played-through difficulty and music. The chosen
//    Difficulty DIP is never touched.
//  - New game (ROM 0x14f0): the handler writes the flag/
//    state long at 0x0425f4 (flag 0, state 6 or 7 for the
//    joining player, ROM 0x151e), clears the checkpoint,
//    copies the never-written debug word 0x042686 (0) into
//    the stage word (ROM 0x15b2), then clears the loop word
//    (ROM 0x15bc). Substituting those two writes is the
//    whole feature.
//  - Arming: a real start is told apart from the attract
//    demo by the demo flag (bit 7 of the flag byte at
//    0x0425f5, set by the attract setup move.l #$800000 at
//    ROM 0xec0, clear for a real game) plus the state write
//    that opens the handler (6/7). The demo writes its own
//    checkpoint+stage long from a table (ROM 0x1686) with
//    the demo flag set, so attract stays original; continue
//    and the second player's join copy checkpoint+stage
//    from 0x042656 into the player struct (ROM 0xfac/0x1012)
//    and never rewrite the stage or loop words, so they are
//    untouched. Stage 1 / Loop 1 never substitutes: the
//    original boot, warning and title are preserved by the
//    top level too, which only auto-starts on a Stage/Loop
//    change.
//
// Hellfire (1P set) alternative (Syl, 2026-12-26): same
// board, different program and RAM layout (disassembly of
// Syl's hellfire1 program, 2026-12-26). Alternating players,
// two structs 0x44 apart: checkpoint 0x04243c/0x042480,
// stage 0x04243e/0x042482, loop 0x042440/0x042484,
// Difficulty base 0x042442, rank 0x042444 (recomputed by
// the program at ROM 0x31ee exactly like the 2P set:
// ((loop*6+stage)*15+checkpoint)>>3 plus the Difficulty
// base, capped at 15), stage music queued from the stage
// word (ROM 0x4352: stage+0xa0, then 0xa9/0xaa). The
// new-game handler (ROM 0x17d0) writes the flag/state long
// at 0x04240e (flag 2, state 5: move.l #$20005 at ROM
// 0x1806), clears both checkpoints, copies the
// never-written debug word 0x0424b2 (0) into both stage
// words (ROM 0x18a4/0x18ae), then clears both loop words
// (ROM 0x18b8/0x18be) -- substituting those four writes is
// the whole feature, so both alternating players start at
// the chosen stage/loop. The demo flag is bit 7 of
// 0x04240f (attract setup move.l #$800000 at ROM 0x129a);
// the demo writes its own checkpoint+stage long from a
// table (ROM 0x19a0) and clears the loop word indirectly
// with the demo flag set, so attract stays original.
// Continue and the alternating turn never rewrite the
// stage or loop words (the only stage/loop writes in the
// program are the handler, the stage-clear increment at
// ROM 0x4376/0x31ba and the ending at ROM 0x4388), so they
// are untouched. MOD bit 3 (hf_1p) selects this layout,
// like Zero Wing (1P).
//============================================================================
module hellfire_stage(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,          // pcb == Hellfire
    input  wire        is_1p,       // MOD bit 3: 1P set layout
    input  wire [2:0]  stage,       // status[16:14], Stage-1 (0-5)
    input  wire [1:0]  loop_sel,    // status[18:17], Loop-1
    input  wire        cpu_cen,     // clk_10M pulse
    input  wire        ram_wr,      // RAM write, low byte strobe
    input  wire        ram_word_wr, // RAM write, both strobes
    input  wire [22:0] cpu_a,       // word address, cpu_a[23:1]
    input  wire [15:0] cpu_dout,
    output wire        subst,       // replace this RAM write
    output wire [15:0] subst_data,
    output wire        in_game      // real game, demo excluded
);
    // Word addresses (byte address >> 1).
    localparam [22:0] FLAG_2P  = 23'h0212fa;  // 0x0425f4
    localparam [22:0] STATE_2P = 23'h0212fb;  // 0x0425f6
    localparam [22:0] STAGE_2P = 23'h02132c;  // 0x042658
    localparam [22:0] LOOP_2P  = 23'h02132d;  // 0x04265a
    localparam [22:0] FLAG_1P  = 23'h021207;  // 0x04240e
    localparam [22:0] STATE_1P = 23'h021208;  // 0x042410
    localparam [22:0] STAGE_1P = 23'h02121f;  // 0x04243e
    localparam [22:0] LOOP_1P  = 23'h021220;  // 0x042440
    // Second alternating player's struct, 0x44 bytes on.
    localparam [22:0] STAGE_1P_B = 23'h021241;  // 0x042482
    localparam [22:0] LOOP_1P_B  = 23'h021242;  // 0x042484

    wire active = en && (stage != 3'd0 || loop_sel != 2'd0);

    reg demo;
    reg [15:0] state;
    reg arm;

    wire flag_wr  = cpu_cen && ram_wr &&
                    (cpu_a == (is_1p ? FLAG_1P : FLAG_2P));
    wire state_wr = cpu_cen && ram_word_wr &&
                    (cpu_a == (is_1p ? STATE_1P : STATE_2P));
    wire stage_wr = ram_word_wr && cpu_dout == 16'd0 &&
                    (is_1p ? (cpu_a == STAGE_1P ||
                              cpu_a == STAGE_1P_B)
                           : (cpu_a == STAGE_2P));
    wire loop_wr  = ram_word_wr && cpu_dout == 16'd0 &&
                    (is_1p ? (cpu_a == LOOP_1P ||
                              cpu_a == LOOP_1P_B)
                           : (cpu_a == LOOP_2P));
    // The 1P handler's last substituted write is the second
    // player's loop clear; the 2P handler's is its only loop
    // clear. Either one disarms.
    wire last_wr  = ram_word_wr && cpu_dout == 16'd0 &&
                    (cpu_a == (is_1p ? LOOP_1P_B : LOOP_2P));

    assign subst = active && arm && (stage_wr || loop_wr);
    assign subst_data = stage_wr ? {13'd0, stage}
                                 : {14'd0, loop_sel};

    // A real game, demo flag clear: the 2P set's join-window
    // states 6/7 (one player in) and 8 (both in); the 1P set
    // plays in state 5.
    assign in_game = en && !demo &&
                     (is_1p ? (state == 16'd5)
                            : (state == 16'd6 || state == 16'd7 ||
                               state == 16'd8));

    always @(posedge clk) begin
        if (rst) begin
            demo  <= 1'b0;
            state <= 16'd0;
            arm   <= 1'b0;
        end else if (en) begin
            if (flag_wr) begin
                // Low byte of the flag word; bit 7 is the
                // demo flag.
                demo <= cpu_dout[7];
                if (cpu_dout[7])
                    arm <= 1'b0;   // attract: never substitute
            end
            if (state_wr) begin
                state <= cpu_dout;
                if (!demo && ((is_1p && cpu_dout == 16'd5) ||
                              (!is_1p && (cpu_dout == 16'd6 ||
                                          cpu_dout == 16'd7))))
                    arm <= active;
                else if (!(cpu_dout == 16'd5 ||
                           cpu_dout == 16'd6 ||
                           cpu_dout == 16'd7 ||
                           cpu_dout == 16'd8))
                    arm <= 1'b0;
            end
            // The handler writes stage then loop back to back
            // (both players' words on the 1P set); the last
            // loop write disarms so nothing later in the game
            // can match.
            if (subst && last_wr)
                arm <= 1'b0;
        end
    end
endmodule
