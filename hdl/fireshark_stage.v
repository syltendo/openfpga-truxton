// fireshark_stage -- Fire Shark / Same! Same! Same! Start Stage
// and Start Loop (Syl, 2026-12-26).
//
// Fire Shark has ten stages (Operation A-J, Toaplan Wiki stage
// list) looping indefinitely (Shmups Wiki). The program has no
// stage word: progression is an area counter, 0-119, twelve
// areas per stage. The area-increment code (main set ROM 0x2e38)
// wraps 119 -> 0 and increments the loop word; rank is recomputed
// from area, loop and the Difficulty-derived base at every area
// change, and the stage music ids cycle 1-5 over the ten stages
// (stages 1/6 -> 1, 2/7 -> 2, 3/8 -> 3, 4/9 -> 4, 5/10 -> 5).
// Seeding checkpoint + area + loop therefore gives the scroll,
// enemies, rank and bullet speed of a played arrival, with the
// Difficulty setting itself untouched.
//
// Stage needs four bits, so the menu encoding keeps the shared
// low field (status 16:14, stage-1 low bits) and puts stage bit 3
// on free status bit 24 (stages 9-10); loop stays on 18:17.
// truxton_top gates bit 24 with pcb == 5 before it reaches the
// reset/autostart watch field, so the leaked 1 on games whose
// presets do not cover bit 24 cannot trigger anything.
//
// Mechanism, from disassembly of Syl's own ROM copies (main
// fireshrk, Same! 2P, Korea easier/harder all share one layout;
// Same! 1P is shifted and flagged by MOD bit 3, fs_1p):
//
//   2P sets: flag word 0x0c1e6a (low-byte bit 7 = demo), state
//   0x0c1e6c, checkpoint 0x0c1eaa, area 0x0c1eac, loop 0x0c1eae,
//   music id 0x0c1eb8, sound queue 0x0c1d02..0x0c1d18. The real
//   start handler (main ROM 0x15e2) runs from the title state 4,
//   clears the flag, writes state 6 or 7, then clears checkpoint
//   and area with clr.l 0x0c1eaa (main ROM 0x1694) before the
//   area init reads them. The attract demo reaches its setup
//   from state 3 with the demo flag set; continue returns from
//   state 8; a second player joining writes state 5 from 6/7.
//
//   1P set: flag 0x0c1afc, state 0x0c1afe, checkpoint/area pairs
//   0x0c1b1a/0x0c1b1c and 0x0c1b5c/0x0c1b5e (alternating players),
//   loop words 0x0c1b1e and 0x0c1b60, music id 0x0c1b2a, sound
//   queue 0x0c1990..0x0c19a6. The start handler (ROM 0x1570)
//   writes flag 0x0002 / state 5 from title state 4, then clears
//   both checkpoint/area pairs; the demo reaches state 5 from
//   state 3 with the demo flag set, and continue re-enters
//   state 5 from gameplay.
//
// On the real start write (previous state 4, demo flag clear,
// chosen Stage/Loop not stock 1/1) this module arms, then:
//   - substitutes the handler's checkpoint/area zero writes with
//     the chosen stage-start area (both alternating pairs on 1P,
//     so the second player starts at the same stage);
//   - seeds the loop word(s) through RAM port B (the handler
//     never clears them, so substitution has nothing to ride on);
//   - substitutes the first music-id write of 1 (new-game spawn,
//     main ROM 0x32c6 / 1P ROM 0x2f32) and the sound-queue write
//     of command 1 that immediately follows it with the chosen
//     stage's music id, then disarms. Seeding the area directly
//     bypasses the area crossing that would queue that music, so
//     without this the stage would play the stage-1 track.
// Attract/demo, continue, join, respawn and stage-clear music
// increments all run disarmed and stay original. Stock Stage 1 /
// Loop 1 arms nothing at all. The boot RAM test cannot arm it:
// marching patterns never write state 6/7 (or 5 on 1P) right
// after state 4.
module fireshark_stage(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,        // pcb == 5 (Fire Shark)
    input  wire        fs_1p,     // Same! Same! Same! (1P) layout
    input  wire [3:0]  stage,     // stage-1, 0-9
    input  wire [1:0]  loop_sel,  // loop-1, 0-2
    input  wire [23:1] cpu_a,     // 68k word address
    input  wire        cpu_cen,   // clk_10M pulse
    input  wire        ram_word_wr, // work RAM word write level
    input  wire [15:0] cpu_din,   // data the CPU is writing
    output wire        subst,     // replace cpu_din this cycle
    output wire [15:0] subst_data,
    output wire        in_game,   // real game running (no demo)
    output wire        b_req,     // RAM port-B seed write
    output wire [13:0] b_addr,    // port-B word offset
    output wire [15:0] b_data
);
    wire [3:0] stage_idx = (stage > 4'd9) ? 4'd9 : stage;
    wire active = en & ((stage_idx != 4'd0) | (loop_sel != 2'd0));

    // Stage-start area (twelve areas per stage; stage 1 starts
    // at area 0 like a stock game) and stage music id (1-5,
    // cycling twice over the ten stages).
    reg [15:0] start_area, start_music;
    always @* begin
        case (stage_idx)
            4'd0: begin start_area = 16'd0;   start_music = 16'd1; end
            4'd1: begin start_area = 16'd12;  start_music = 16'd2; end
            4'd2: begin start_area = 16'd24;  start_music = 16'd3; end
            4'd3: begin start_area = 16'd36;  start_music = 16'd4; end
            4'd4: begin start_area = 16'd48;  start_music = 16'd5; end
            4'd5: begin start_area = 16'd60;  start_music = 16'd1; end
            4'd6: begin start_area = 16'd72;  start_music = 16'd2; end
            4'd7: begin start_area = 16'd84;  start_music = 16'd3; end
            4'd8: begin start_area = 16'd96;  start_music = 16'd4; end
            default: begin start_area = 16'd108; start_music = 16'd5; end
        endcase
    end

    // Tracking pulses on the CPU enable; substitution is a
    // level so ram_data_in is replaced for the whole write.
    wire wr = en & ram_word_wr;

    // Snooped addresses, per layout (byte addresses; cpu_a is
    // the word address, so compare against addr[23:1]).
    wire flag_wr  = wr & (cpu_a == (fs_1p ? 23'h060d7e : 23'h060f35));
    wire state_wr = wr & (cpu_a == (fs_1p ? 23'h060d7f : 23'h060f36));
    wire cp_wr    = wr & (cpu_a == (fs_1p ? 23'h060d8d : 23'h060f55));
    wire area_wr  = wr & (cpu_a == (fs_1p ? 23'h060d8e : 23'h060f56));
    wire cp2_wr   = wr & fs_1p & (cpu_a == 23'h060dae);
    wire area2_wr = wr & fs_1p & (cpu_a == 23'h060daf);
    wire music_wr = wr & (cpu_a == (fs_1p ? 23'h060d95 : 23'h060f5c));
    wire queue_wr = wr & (fs_1p ? (cpu_a >= 23'h060cc8 &&
                                   cpu_a <= 23'h060cd3)
                                : (cpu_a >= 23'h060e81 &&
                                   cpu_a <= 23'h060e8c));

    reg [15:0] state = 16'd0;
    reg        demo  = 1'b0;
    reg        arm   = 1'b0;
    reg        area_done  = 1'b0;
    reg        music_done = 1'b0;
    reg [1:0]  b_cnt = 2'd0;

    wire start_write = state_wr & (state == 16'd4) & ~demo &
        (fs_1p ? (cpu_din == 16'd5)
               : (cpu_din == 16'd6 || cpu_din == 16'd7));

    // The handler clears checkpoint/area (both pairs on 1P);
    // substitute the chosen stage-start area for those zeroes.
    wire area_subst = arm & ~area_done & (cpu_din == 16'd0) &
                      (cp_wr | area_wr | cp2_wr | area2_wr);
    wire area_last  = fs_1p ? area2_wr : area_wr;
    // First music reset of the new game, then its queue write.
    wire music_subst = arm & area_done & ~music_done & music_wr &
                       (cpu_din == 16'd1);
    wire queue_subst = arm & music_done & queue_wr &
                       (cpu_din == 16'd1);

    assign subst = area_subst | music_subst | queue_subst;
    assign subst_data = area_subst ? start_area : start_music;

    assign in_game = en & ~demo &
        (fs_1p ? (state == 16'd5)
               : (state >= 16'd5 && state <= 16'd8));

    // Loop word seed through port B, right after the last
    // checkpoint/area substitution: one word on the 2P sets
    // (0x0c1eae), both alternating copies on 1P (0x0c1b1e then
    // 0x0c1b60). Port-B address is the RAM word offset.
    assign b_req  = en & (b_cnt != 2'd0);
    assign b_addr = !fs_1p        ? 14'h0f57 :
                    (b_cnt == 2'd2) ? 14'h0d8f : 14'h0db0;
    assign b_data = {14'd0, loop_sel};

    always @(posedge clk) begin
        if (rst) begin
            state <= 16'd0;
            demo <= 1'b0;
            arm <= 1'b0;
            area_done <= 1'b0;
            music_done <= 1'b0;
            b_cnt <= 2'd0;
        end else begin
            if (flag_wr & cpu_cen)
                demo <= cpu_din[7];
            if (state_wr & cpu_cen)
                state <= cpu_din;
            if (active & start_write & cpu_cen) begin
                arm <= 1'b1;
                area_done <= 1'b0;
                music_done <= 1'b0;
            end else if (queue_subst & cpu_cen) begin
                arm <= 1'b0;
            end
            if (area_subst & area_last & cpu_cen) begin
                area_done <= 1'b1;
                b_cnt <= fs_1p ? 2'd2 : 2'd1;
            end else if (b_cnt != 2'd0) begin
                b_cnt <= b_cnt - 2'd1;
            end
            if (music_subst & cpu_cen)
                music_done <= 1'b1;
        end
    end
endmodule
