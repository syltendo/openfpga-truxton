// Unit test for vimana_stage: the real write sequences
// (attract tail state 4/8 + flag 0x0080, demo state 0xc
// with attract set, real-start tail state 0xc then flag
// 0x0000, game-over flag 0x0080, boot RAM-test clear sweep
// writing flag 0 at reset) are replayed at the RAM-write
// level, and the RAM port-B seed sequence (scroll high/
// low, loop) is checked word by word. Stage 6 / Loop 3,
// loop-only, stock Stage 1 / Loop 1 (nothing seeded),
// clamp stage 7 -> 6 and another game (en = 0) included.
// Run: iverilog -o /tmp/tb_vmstage sim/tb_vimana_stage.v \
//        hdl/vimana_stage.v && vvp /tmp/tb_vmstage
`timescale 1ns/1ps
module tb_vimana_stage;
    reg        clk = 0;
    reg        rst = 1;
    reg        en = 1;
    reg  [2:0] stage = 0;
    reg  [1:0] loop_sel = 0;
    reg        cpu_cen = 0;
    reg        ram_word_wr = 0;
    reg  [22:0] cpu_a = 0;
    reg  [15:0] cpu_dout = 0;
    wire       b_req;
    wire [13:0] b_addr;
    wire [15:0] b_data;
    wire       in_game;
    integer errors = 0;

    localparam [22:0] FLAG  = 23'h2400a1;  // 0x480142
    localparam [22:0] STATE = 23'h240003;  // 0x480006

    vimana_stage dut(.clk(clk), .rst(rst), .en(en),
                     .stage(stage), .loop_sel(loop_sel),
                     .cpu_cen(cpu_cen),
                     .ram_word_wr(ram_word_wr),
                     .cpu_a(cpu_a), .cpu_dout(cpu_dout),
                     .b_req(b_req), .b_addr(b_addr),
                     .b_data(b_data), .b_ack(b_req),
                     .in_game(in_game));

    always #5 clk = ~clk;

    task wr(input [22:0] addr, input [15:0] data);
        begin
            @(negedge clk);
            cpu_a = addr; cpu_dout = data;
            ram_word_wr = 1; cpu_cen = 1;
            @(posedge clk);
            @(negedge clk);
            ram_word_wr = 0; cpu_cen = 0;
        end
    endtask

    task expect_seed(input [31:0] exp_scroll,
                     input [15:0] exp_loop,
                     input [255:0] what);
        integer i;
        reg [13:0] exp_addr [0:2];
        reg [15:0] exp_data [0:2];
        begin
            exp_addr[0] = 14'h019d; exp_data[0] = exp_scroll[31:16];
            exp_addr[1] = 14'h019e; exp_data[1] = exp_scroll[15:0];
            exp_addr[2] = 14'h01dd; exp_data[2] = exp_loop;
            for (i = 0; i < 3; i = i + 1) begin
                if (!b_req || b_addr !== exp_addr[i] ||
                    b_data !== exp_data[i]) begin
                    errors = errors + 1;
                    $display("FAIL %0s seed %0d: req=%b addr=%h data=%h expected %h/%h",
                             what, i, b_req, b_addr, b_data,
                             exp_addr[i], exp_data[i]);
                end
                @(posedge clk); @(negedge clk);
            end
            if (b_req) begin
                errors = errors + 1;
                $display("FAIL %0s: b_req stuck after seed", what);
            end
        end
    endtask

    task expect_no_seed(input [255:0] what);
        integer i;
        begin
            for (i = 0; i < 6; i = i + 1) begin
                if (b_req) begin
                    errors = errors + 1;
                    $display("FAIL %0s: unexpected seed addr=%h data=%h",
                             what, b_addr, b_data);
                end
                @(posedge clk); @(negedge clk);
            end
        end
    endtask

    task expect_in_game(input exp, input [255:0] what);
        begin
            if (in_game !== exp) begin
                errors = errors + 1;
                $display("FAIL %0s: in_game=%b expected %b",
                         what, in_game, exp);
            end
        end
    endtask

    // Attract title tail, then the real-start tail.
    task title_then_start;
        begin
            wr(STATE, 16'h0004);
            wr(FLAG,  16'h0080);
            wr(STATE, 16'h000c);
            wr(FLAG,  16'h0000);
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        @(negedge clk); rst = 0;
        expect_in_game(0, "boot");

        // Boot RAM-test clear sweep writes flag 0 (and state
        // 0) before any attract: must not arm or start.
        stage = 5; loop_sel = 2;   // Stage 6 / Loop 3
        wr(STATE, 16'h0000);
        wr(FLAG,  16'h0000);
        expect_no_seed("boot sweep");
        expect_in_game(0, "boot sweep");

        // Attract demo: state 8, flag attract, then state
        // 0xc demo setup with attract still set: no seed,
        // not in game.
        wr(STATE, 16'h0008);
        wr(FLAG,  16'h0080);
        wr(STATE, 16'h000c);
        expect_no_seed("demo");
        expect_in_game(0, "demo");

        // Real start Stage 6 / Loop 3.
        title_then_start;
        expect_seed(32'h0044c000, 16'd2, "stage6 loop3");
        expect_in_game(1, "stage6 loop3");

        // Continue / join never write the flag word; a
        // state reuse write during play must not reseed.
        wr(STATE, 16'h1234);
        expect_no_seed("continue/join");
        expect_in_game(1, "continue/join");

        // Game over: attract set again.
        wr(STATE, 16'h0004);
        wr(FLAG,  16'h0080);
        expect_in_game(0, "game over");

        // Loop-only Stage 1 / Loop 2: scroll 0 seeded.
        stage = 0; loop_sel = 1;
        title_then_start;
        expect_seed(32'h00000000, 16'd1, "loop only");
        wr(FLAG, 16'h0080);

        // Stage 2 boundary.
        stage = 1; loop_sel = 0;
        title_then_start;
        expect_seed(32'h000dc000, 16'd0, "stage2");
        wr(FLAG, 16'h0080);

        // Clamp: stage field 7 behaves as Stage 6.
        stage = 7; loop_sel = 0;
        title_then_start;
        expect_seed(32'h0044c000, 16'd0, "clamp");
        wr(FLAG, 16'h0080);

        // Stock Stage 1 / Loop 1: nothing seeded, but the
        // real game is still reported for auto-start.
        stage = 0; loop_sel = 0;
        title_then_start;
        expect_no_seed("stock");
        expect_in_game(1, "stock");
        wr(FLAG, 16'h0080);
        expect_in_game(0, "stock game over");

        // Another game: en = 0, nothing happens.
        en = 0; stage = 5; loop_sel = 2;
        title_then_start;
        expect_no_seed("en=0");
        expect_in_game(0, "en=0");

        if (errors == 0)
            $display("PASS tb_vimana_stage");
        else
            $display("FAIL tb_vimana_stage: %0d errors", errors);
        $finish;
    end
endmodule
