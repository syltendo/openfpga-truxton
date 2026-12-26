// Unit test for fireshark_stage: the real write sequences
// from disassembly of Syl's own ROM copies are replayed at
// the RAM-write level for both layouts.
//
// 2P sets (main Fire Shark, Same! Same! Same! 2P, Korea
// easier/harder -- identical RAM layout): attract demo flag
// 0x8000 / state 3 -> 5, title state 4, start handler
// (main ROM 0x15e2) clearing the flag, writing state 6 (P1)
// or 7 (P2), then clr.l checkpoint/area 0x0c1eaa/0x0c1eac
// (ROM 0x1694); new-game spawn music id 1 at 0x0c1eb8
// (ROM 0x32c6) and its sound-queue write at 0x0c1d02..;
// stage-clear music increment, P2 join (state 5 from 6) and
// continue (state 6 from 8) must not reseed.
//
// 1P set (Same! Same! Same! 1P, MOD bit 3): flag 0x0c1afc,
// state 0x0c1afe, start handler (ROM 0x1570) writing flag
// 0x0002 / state 5 from title state 4, clearing both
// alternating checkpoint/area pairs 0x0c1b1a/0x0c1b1c and
// 0x0c1b5c/0x0c1b5e; music id 0x0c1b2a, queue 0x0c1990..;
// demo state 3 -> 5 with the demo flag, continue state 5
// from gameplay, neither reseeds.
//
// Stage 9/10 (the status-bit-24 high bit, stage index 8/9),
// Loop-only, stock Stage 1 / Loop 1 and another game
// (en = 0) included. The port-B loop seed is checked word
// by word.
// Run: iverilog -o /tmp/tb_fsstage sim/tb_fireshark_stage.v \
//        hdl/fireshark_stage.v && vvp /tmp/tb_fsstage
`timescale 1ns/1ps
module tb_fireshark_stage;
    reg        clk = 0;
    reg        rst = 1;
    reg        en = 1;
    reg        fs_1p = 0;
    reg  [3:0] stage = 0;
    reg  [1:0] loop_sel = 0;
    reg        cpu_cen = 0;
    reg        ram_word_wr = 0;
    reg  [23:1] cpu_a = 0;
    reg  [15:0] cpu_din = 0;
    wire       subst;
    wire [15:0] subst_data;
    wire       in_game;
    wire       b_req;
    wire [13:0] b_addr;
    wire [15:0] b_data;
    integer errors = 0;

    fireshark_stage dut(.clk(clk), .rst(rst), .en(en),
                        .fs_1p(fs_1p), .stage(stage),
                        .loop_sel(loop_sel), .cpu_a(cpu_a),
                        .cpu_cen(cpu_cen),
                        .ram_word_wr(ram_word_wr),
                        .cpu_din(cpu_din), .subst(subst),
                        .subst_data(subst_data),
                        .in_game(in_game), .b_req(b_req),
                        .b_addr(b_addr), .b_data(b_data));

    always #5 clk = ~clk;

    // One CPU word write at a byte address, checking the
    // substitution the module asks for in that cycle.
    task wr(input [23:0] addr, input [15:0] data,
            input exp_subst, input [15:0] exp_data,
            input [255:0] what);
        begin
            @(negedge clk);
            cpu_a = addr[23:1]; cpu_din = data;
            cpu_cen = 1; ram_word_wr = 1;
            #1;
            if( subst !== exp_subst ||
                (exp_subst && subst_data !== exp_data) ) begin
                errors = errors + 1;
                $display("FAIL %0s: subst=%b data=%0d expected %b/%0d",
                         what, subst, subst_data, exp_subst, exp_data);
            end
            @(posedge clk);
            @(negedge clk);
            cpu_cen = 0; ram_word_wr = 0;
        end
    endtask

    task expect_b(input [13:0] exp_addr, input [15:0] exp_data,
                  input [255:0] what);
        begin
            #1;
            if( !b_req || b_addr !== exp_addr ||
                b_data !== exp_data ) begin
                errors = errors + 1;
                $display("FAIL %0s: b_req=%b addr=%h data=%0d expected %h/%0d",
                         what, b_req, b_addr, b_data,
                         exp_addr, exp_data);
            end
            @(posedge clk);
            @(negedge clk);
        end
    endtask

    task expect_no_b(input [255:0] what);
        begin
            #1;
            if( b_req ) begin
                errors = errors + 1;
                $display("FAIL %0s: unexpected port-B write %h/%0d",
                         what, b_addr, b_data);
            end
            @(posedge clk);
            @(negedge clk);
        end
    endtask

    task expect_in_game(input exp, input [255:0] what);
        begin
            @(negedge clk);
            if( in_game !== exp ) begin
                errors = errors + 1;
                $display("FAIL %0s: in_game=%b expected %b",
                         what, in_game, exp);
            end
        end
    endtask

    task do_reset;
        begin
            @(negedge clk); rst = 1;
            repeat (3) @(posedge clk);
            @(negedge clk); rst = 0;
        end
    endtask

    initial begin
        // ---- 2P: Stage 9 (index 8), Loop 3, P1 start ----
        stage = 4'd8; loop_sel = 2'd2; fs_1p = 0; en = 1;
        do_reset;
        // Attract demo: flag 0x0080, state 3 -> 5, demo area
        // copy; nothing substituted, not in game.
        wr(24'h0c1e6a, 16'h0080, 0, 0, "2p demo flag");
        wr(24'h0c1e6c, 16'd3, 0, 0, "2p demo state 3");
        wr(24'h0c1e6c, 16'd5, 0, 0, "2p demo state 5");
        wr(24'h0c1eaa, 16'd97, 0, 0, "2p demo checkpoint");
        wr(24'h0c1eac, 16'd97, 0, 0, "2p demo area");
        expect_in_game(0, "2p demo not in game");
        // Title state 4, then the real start handler.
        wr(24'h0c1e6a, 16'h0000, 0, 0, "2p title flag");
        wr(24'h0c1e6c, 16'd4, 0, 0, "2p title state 4");
        wr(24'h0c1e68, 16'd0, 0, 0, "2p handler clr.l hi");
        wr(24'h0c1e6a, 16'd0, 0, 0, "2p handler flag clear");
        wr(24'h0c1e6c, 16'd6, 0, 0, "2p handler state 6");
        expect_in_game(1, "2p in game");
        // clr.l checkpoint/area -> stage 9 area 96.
        wr(24'h0c1eaa, 16'd0, 1, 16'd96, "2p checkpoint subst");
        wr(24'h0c1eac, 16'd0, 1, 16'd96, "2p area subst");
        expect_b(14'h0f57, 16'd2, "2p loop seed");
        expect_no_b("2p loop seed done");
        // Spawn music id 1 -> stage 9 music 4, queue follows.
        wr(24'h0c1eb8, 16'd1, 1, 16'd4, "2p music subst");
        wr(24'h0c1d02, 16'd4, 0, 0, "2p intro sound untouched");
        wr(24'h0c1d04, 16'd1, 1, 16'd4, "2p queue subst");
        // Disarmed: stage-clear music increment and area
        // advance stay original.
        wr(24'h0c1eb8, 16'd5, 0, 0, "2p stage-clear music");
        wr(24'h0c1d02, 16'd5, 0, 0, "2p stage-clear queue");
        wr(24'h0c1eac, 16'd108, 0, 0, "2p area advance");
        wr(24'h0c1eaa, 16'd108, 0, 0, "2p checkpoint advance");
        // P2 join: state 5 from 6, no reseed.
        wr(24'h0c1e6c, 16'd5, 0, 0, "2p join state 5");
        wr(24'h0c1eaa, 16'd0, 0, 0, "2p join no subst");
        wr(24'h0c1eb8, 16'd1, 0, 0, "2p join music untouched");
        // Continue: state 8 -> 6, no reseed.
        wr(24'h0c1e6c, 16'd8, 0, 0, "2p game over state 8");
        wr(24'h0c1e6c, 16'd6, 0, 0, "2p continue state 6");
        wr(24'h0c1eaa, 16'd0, 0, 0, "2p continue no subst");
        expect_no_b("2p continue no seed");

        // ---- 2P: Stage 10 (index 9), Loop 1, P2 start ----
        stage = 4'd9; loop_sel = 2'd0;
        do_reset;
        wr(24'h0c1e6a, 16'h0000, 0, 0, "2p s10 flag");
        wr(24'h0c1e6c, 16'd4, 0, 0, "2p s10 title");
        wr(24'h0c1e6a, 16'd0, 0, 0, "2p s10 handler flag");
        wr(24'h0c1e6c, 16'd7, 0, 0, "2p s10 state 7");
        wr(24'h0c1eaa, 16'd0, 1, 16'd108, "2p s10 checkpoint");
        wr(24'h0c1eac, 16'd0, 1, 16'd108, "2p s10 area");
        expect_b(14'h0f57, 16'd0, "2p s10 loop seed");
        wr(24'h0c1eb8, 16'd1, 1, 16'd5, "2p s10 music");
        wr(24'h0c1d02, 16'd1, 1, 16'd5, "2p s10 queue");

        // ---- 2P: Loop-only (Stage 1, Loop 2) ----
        stage = 4'd0; loop_sel = 2'd1;
        do_reset;
        wr(24'h0c1e6c, 16'd4, 0, 0, "2p loop title");
        wr(24'h0c1e6c, 16'd6, 0, 0, "2p loop state 6");
        wr(24'h0c1eaa, 16'd0, 1, 16'd0, "2p loop checkpoint");
        wr(24'h0c1eac, 16'd0, 1, 16'd0, "2p loop area");
        expect_b(14'h0f57, 16'd1, "2p loop-only seed");
        wr(24'h0c1eb8, 16'd1, 1, 16'd1, "2p loop music");
        wr(24'h0c1d02, 16'd1, 1, 16'd1, "2p loop queue");

        // ---- 2P: stock Stage 1 / Loop 1 does nothing ----
        stage = 4'd0; loop_sel = 2'd0;
        do_reset;
        wr(24'h0c1e6c, 16'd4, 0, 0, "2p stock title");
        wr(24'h0c1e6c, 16'd6, 0, 0, "2p stock state 6");
        wr(24'h0c1eaa, 16'd0, 0, 0, "2p stock checkpoint");
        wr(24'h0c1eac, 16'd0, 0, 0, "2p stock area");
        expect_no_b("2p stock no seed");
        wr(24'h0c1eb8, 16'd1, 0, 0, "2p stock music");
        wr(24'h0c1d02, 16'd1, 0, 0, "2p stock queue");
        expect_in_game(1, "2p stock in game");

        // ---- Another game (en = 0) does nothing ----
        stage = 4'd5; loop_sel = 2'd1; en = 0;
        do_reset;
        wr(24'h0c1e6c, 16'd4, 0, 0, "en0 title");
        wr(24'h0c1e6c, 16'd6, 0, 0, "en0 state 6");
        wr(24'h0c1eaa, 16'd0, 0, 0, "en0 checkpoint");
        wr(24'h0c1eac, 16'd0, 0, 0, "en0 area");
        expect_no_b("en0 no seed");
        expect_in_game(0, "en0 not in game");
        en = 1;

        // ---- 1P: Stage 6 (index 5), Loop 2 ----
        stage = 4'd5; loop_sel = 2'd1; fs_1p = 1;
        do_reset;
        // Demo: flag 0x0080, state 3 -> 5, demo area copy.
        wr(24'h0c1afc, 16'h0080, 0, 0, "1p demo flag");
        wr(24'h0c1afe, 16'd3, 0, 0, "1p demo state 3");
        wr(24'h0c1afe, 16'd5, 0, 0, "1p demo state 5");
        wr(24'h0c1b1a, 16'd62, 0, 0, "1p demo checkpoint");
        expect_in_game(0, "1p demo not in game");
        // Title, then start handler: flag 0x0002, state 5.
        wr(24'h0c1afc, 16'h0000, 0, 0, "1p title flag");
        wr(24'h0c1afe, 16'd4, 0, 0, "1p title state 4");
        wr(24'h0c1afc, 16'h0002, 0, 0, "1p handler flag");
        wr(24'h0c1afe, 16'd5, 0, 0, "1p handler state 5");
        expect_in_game(1, "1p in game");
        // Both alternating pairs -> stage 6 area 60.
        wr(24'h0c1b1a, 16'd0, 1, 16'd60, "1p checkpoint subst");
        wr(24'h0c1b1c, 16'd0, 1, 16'd60, "1p area subst");
        wr(24'h0c1b5c, 16'd0, 1, 16'd60, "1p checkpoint2 subst");
        wr(24'h0c1b5e, 16'd0, 1, 16'd60, "1p area2 subst");
        expect_b(14'h0d8f, 16'd1, "1p loop seed");
        expect_b(14'h0db0, 16'd1, "1p loop2 seed");
        expect_no_b("1p loop seeds done");
        // Stage 6 music is 1 again: substitution is a no-op
        // value but must still arm/disarm in order.
        wr(24'h0c1b2a, 16'd1, 1, 16'd1, "1p music subst");
        wr(24'h0c1990, 16'd1, 1, 16'd1, "1p queue subst");
        // Continue re-enters state 5 from gameplay: no reseed.
        wr(24'h0c1afe, 16'd5, 0, 0, "1p continue state 5");
        wr(24'h0c1b1a, 16'd0, 0, 0, "1p continue no subst");
        wr(24'h0c1b5c, 16'd0, 0, 0, "1p continue no subst 2");
        expect_no_b("1p continue no seed");
        // Stage-clear music increment untouched.
        wr(24'h0c1b2a, 16'd2, 0, 0, "1p stage-clear music");
        wr(24'h0c1990, 16'd2, 0, 0, "1p stage-clear queue");

        // ---- 1P: Stage 3, Loop 1 (music 3) ----
        stage = 4'd2; loop_sel = 2'd0;
        do_reset;
        wr(24'h0c1afe, 16'd4, 0, 0, "1p s3 title");
        wr(24'h0c1afc, 16'h0002, 0, 0, "1p s3 flag");
        wr(24'h0c1afe, 16'd5, 0, 0, "1p s3 state 5");
        wr(24'h0c1b1a, 16'd0, 1, 16'd24, "1p s3 checkpoint");
        wr(24'h0c1b1c, 16'd0, 1, 16'd24, "1p s3 area");
        wr(24'h0c1b5c, 16'd0, 1, 16'd24, "1p s3 checkpoint2");
        wr(24'h0c1b5e, 16'd0, 1, 16'd24, "1p s3 area2");
        expect_b(14'h0d8f, 16'd0, "1p s3 loop seed");
        expect_b(14'h0db0, 16'd0, "1p s3 loop2 seed");
        wr(24'h0c1b2a, 16'd1, 1, 16'd3, "1p s3 music");
        wr(24'h0c1990, 16'd1, 1, 16'd3, "1p s3 queue");

        if( errors == 0 )
            $display("tb_fireshark_stage: PASS");
        else
            $display("tb_fireshark_stage: %0d FAILURES", errors);
        $finish;
    end
endmodule
