// Unit test for outzone_stage: the real write sequences
// (attract demo flag/state, title state 4, start handler
// ROM 0xea6 writing state 7 for player 1 / 5 for player 2,
// state-5 intro music word 2 at ROM 0xf4a, demo
// checkpoint+stage long copy ROM 0xf9c, stage-clear
// increment ROM 0x1f14, join/continue state writes in
// states 6-9) are replayed at the RAM-write level, and
// the RAM port-B seed sequence (checkpoint/stage/loop/
// music) is checked word by word. Loop-only, Stage 1 /
// Loop 1 (stock, nothing seeded) and another game
// (en = 0) included.
// Run: iverilog -o /tmp/tb_ozstage sim/tb_outzone_stage.v \
//        hdl/outzone_stage.v && vvp /tmp/tb_ozstage
`timescale 1ns/1ps
module tb_outzone_stage;
    reg        clk = 0;
    reg        rst = 1;
    reg        en = 1;
    reg  [2:0] stage = 0;
    reg  [1:0] loop_sel = 0;
    reg        cpu_cen = 0;
    reg        ram_wr = 0;
    reg        ram_word_wr = 0;
    reg  [22:0] cpu_a = 0;
    reg  [15:0] cpu_dout = 0;
    wire       subst;
    wire [15:0] subst_data;
    wire       b_req;
    wire [13:0] b_addr;
    wire [15:0] b_data;
    wire       in_game;
    integer errors = 0;

    // Port B always free in this bench: ack = req, so the
    // seed sequence steps one word per clock.
    outzone_stage dut(.clk(clk), .rst(rst), .en(en),
                      .stage(stage), .loop_sel(loop_sel),
                      .cpu_cen(cpu_cen), .ram_wr(ram_wr),
                      .ram_word_wr(ram_word_wr),
                      .cpu_a(cpu_a), .cpu_dout(cpu_dout),
                      .subst(subst), .subst_data(subst_data),
                      .b_req(b_req), .b_addr(b_addr),
                      .b_data(b_data), .b_ack(b_req),
                      .in_game(in_game));

    always #5 clk = ~clk;

    task wr(input [22:0] addr, input [15:0] data,
            input exp_subst, input [15:0] exp_data,
            input [255:0] what);
        begin
            @(negedge clk);
            cpu_a = addr; cpu_dout = data;
            ram_wr = 1; ram_word_wr = 1; cpu_cen = 1;
            #1;
            if( subst !== exp_subst ||
                (exp_subst && subst_data !== exp_data) ) begin
                errors = errors + 1;
                $display("FAIL %0s: subst=%b data=%0d expected %b/%0d",
                         what, subst, subst_data, exp_subst, exp_data);
            end
            @(posedge clk);
            @(negedge clk);
            ram_wr = 0; ram_word_wr = 0; cpu_cen = 0;
        end
    endtask

    // After a start write, the four seed words must appear
    // on port B in order, then req drops.
    task expect_seed(input [15:0] exp_stage,
                     input [15:0] exp_loop,
                     input [15:0] exp_music,
                     input [255:0] what);
        integer i;
        reg [13:0] exp_addr [0:3];
        reg [15:0] exp_data [0:3];
        begin
            exp_addr[0] = 14'h0600; exp_data[0] = 16'd0;
            exp_addr[1] = 14'h0601; exp_data[1] = exp_stage;
            exp_addr[2] = 14'h0602; exp_data[2] = exp_loop;
            exp_addr[3] = 14'h05c2; exp_data[3] = exp_music;
            for( i = 0; i < 4; i = i + 1 ) begin
                #1;
                if( !b_req || b_addr !== exp_addr[i] ||
                    b_data !== exp_data[i] ) begin
                    errors = errors + 1;
                    $display("FAIL %0s seed %0d: req=%b addr=%h data=%0d expected %h/%0d",
                             what, i, b_req, b_addr, b_data,
                             exp_addr[i], exp_data[i]);
                end
                @(posedge clk);
                @(negedge clk);
            end
            if( b_req ) begin
                errors = errors + 1;
                $display("FAIL %0s: seed sequence did not end", what);
            end
        end
    endtask

    task expect_no_seed(input [255:0] what);
        integer i;
        begin
            for( i = 0; i < 6; i = i + 1 ) begin
                @(negedge clk);
                if( b_req ) begin
                    errors = errors + 1;
                    $display("FAIL %0s: unexpected seed addr=%h data=%0d",
                             what, b_addr, b_data);
                end
                @(posedge clk);
            end
        end
    endtask

    task check_in_game(input expected, input [255:0] what);
        begin
            #1;
            if( in_game !== expected ) begin
                errors = errors + 1;
                $display("FAIL %0s: in_game=%b expected %b",
                         what, in_game, expected);
            end
        end
    endtask

    // Word addresses.
    localparam FLAG  = 23'h1205e4, STATE = 23'h1205e5,
               MUSIC = 23'h1205c2,
               CHK   = 23'h120600, STAGE = 23'h120601,
               LOOP  = 23'h120602;

    initial begin
        @(posedge clk); @(negedge clk); rst = 0;

        // --- Stage 4 / Loop 2, player 1 starts (state 7) ---
        stage = 3; loop_sel = 1;
        // Attract: demo flag set, ranking state 2.
        wr(FLAG, 16'h0080, 0, 0, "demo flag set");
        wr(STATE, 16'd2, 0, 0, "ranking state");
        check_in_game(0, "attract not in game");
        // Coin: flag cleared, title state 4.
        wr(FLAG, 16'h0000, 0, 0, "flag clear");
        wr(STATE, 16'd4, 0, 0, "title state");
        check_in_game(0, "title not in game");
        expect_no_seed("title");
        // Start handler: state 7, seed follows.
        wr(STATE, 16'd7, 0, 0, "P1 start state 7");
        expect_seed(3, 1, 7, "stage4 loop2");
        check_in_game(1, "P1 game running");
        // State 7 never writes the intro music word; a
        // stray write of 2 there is not substituted (the
        // port-B seed already set the music word).
        wr(MUSIC, 16'd2, 0, 0, "no music subst in state 7");
        // Stage clear increments the stage word: untouched.
        wr(STAGE, 16'd4, 0, 0, "stage clear increment");
        expect_no_seed("stage clear");
        // Join window / continue: state writes from inside
        // the game never reseed.
        wr(STATE, 16'd6, 0, 0, "join state 6");
        wr(STATE, 16'd9, 0, 0, "game over state 9");
        check_in_game(1, "continue countdown");
        wr(STATE, 16'd7, 0, 0, "continue state 7");
        expect_no_seed("continue");
        wr(MUSIC, 16'd2, 0, 0, "no music subst after continue");

        // --- Stage 7 / Loop 3, player 2 starts (state 5) ---
        stage = 6; loop_sel = 2;
        wr(FLAG, 16'h0000, 0, 0, "flag clear 2");
        wr(STATE, 16'd4, 0, 0, "title state 2");
        wr(STATE, 16'd5, 0, 0, "P2 start state 5");
        expect_seed(6, 2, 10, "stage7 loop3");
        wr(MUSIC, 16'd2, 1, 10, "music subst stage7");
        check_in_game(1, "P2 game running");

        // --- Attract demo: state 3 -> 5, demo flag set ---
        wr(FLAG, 16'h0080, 0, 0, "demo flag set 2");
        wr(STATE, 16'd4, 0, 0, "demo title state");
        wr(STATE, 16'd3, 0, 0, "demo state 3");
        wr(STATE, 16'd5, 0, 0, "demo state 5");
        expect_no_seed("demo");
        // Demo checkpoint+stage long copy (checkpoint 2,
        // stage 1) and no music substitution.
        wr(CHK, 16'd2, 0, 0, "demo checkpoint");
        wr(STAGE, 16'd1, 0, 0, "demo stage");
        wr(MUSIC, 16'd2, 0, 0, "demo music untouched");
        check_in_game(0, "demo not in game");

        // --- Loop only: Stage 1 / Loop 3 ---
        stage = 0; loop_sel = 2;
        wr(FLAG, 16'h0000, 0, 0, "flag clear 3");
        wr(STATE, 16'd4, 0, 0, "title state 3");
        wr(STATE, 16'd7, 0, 0, "P1 start loop only");
        expect_seed(0, 2, 6, "stage1 loop3");
        wr(MUSIC, 16'd2, 0, 0, "no music subst state7 loop3");

        // --- Stage 1 / Loop 1: stock, nothing seeded ---
        stage = 0; loop_sel = 0;
        wr(STATE, 16'd4, 0, 0, "title state 4");
        wr(STATE, 16'd7, 0, 0, "P1 start stock");
        expect_no_seed("stock");
        wr(MUSIC, 16'd2, 0, 0, "stock music untouched");
        check_in_game(1, "stock game running");

        // --- Boot RAM test patterns: no seed, no subst ---
        // Marching patterns (1,2,4,...) sweep flag, state
        // and music words; the readback compare must see
        // the pattern, so nothing may substitute or seed.
        stage = 3; loop_sel = 1;
        wr(MUSIC, 16'd1, 0, 0, "ramtest music 1");
        wr(MUSIC, 16'd2, 0, 0, "ramtest music 2");
        wr(FLAG, 16'h0080, 0, 0, "ramtest flag pattern");
        wr(FLAG, 16'h0000, 0, 0, "ramtest flag clear");
        wr(STATE, 16'd1, 0, 0, "ramtest state 1");
        wr(STATE, 16'd2, 0, 0, "ramtest state 2");
        wr(STATE, 16'd4, 0, 0, "ramtest state 4");
        wr(STATE, 16'd8, 0, 0, "ramtest state 8");
        wr(STATE, 16'd0, 0, 0, "ramtest state clear");
        expect_no_seed("ramtest");

        // --- Another game: en = 0 ---
        stage = 3; loop_sel = 1; en = 0;
        wr(FLAG, 16'h0000, 0, 0, "other game flag");
        wr(STATE, 16'd4, 0, 0, "other game title");
        wr(STATE, 16'd7, 0, 0, "other game start");
        expect_no_seed("other game");
        wr(MUSIC, 16'd2, 0, 0, "other game music");
        check_in_game(0, "other game not in game");

        if( errors == 0 )
            $display("PASS tb_outzone_stage");
        else
            $display("FAIL tb_outzone_stage: %0d errors", errors);
        $finish;
    end
endmodule
