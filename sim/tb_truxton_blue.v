`default_nettype none
// Unit test for truxton_blue + smart Turbo Shot gating:
// active-weapon word 0x081842 values 0/8 keep the turbo
// pulse train, 0x10 (blue homing weapon) suspends it (Shot
// held steady), pending-word and other-address writes and
// en=0 (other games) never suspend.
// Run: verilator --binary --timing --top-module
//        tb_truxton_blue sim/tb_truxton_blue.v \
//        hdl/truxton_turbo.v
`timescale 1ns/1ps
module tb_truxton_blue;
    reg        clk = 0;
    reg        rst = 1;
    reg        en = 1;
    reg        cpu_cen = 0;
    reg        ram_wr = 0;
    reg [23:1] cpu_a = 0;
    reg [7:0]  cpu_dout = 0;
    wire       blue;
    integer    errors = 0;
    integer    i;

    localparam [23:1] ACTIVE  = 23'h040c21;  // 0x081842
    localparam [23:1] PENDING = 23'h040c20;  // 0x081840

    truxton_blue dut(.clk(clk), .rst(rst), .en(en),
                     .cpu_cen(cpu_cen), .ram_wr(ram_wr),
                     .cpu_a(cpu_a), .cpu_dout(cpu_dout),
                     .blue(blue));

    // Turbo gate for one player, Shot held the whole time.
    reg        frame_tick = 0;
    wire [15:0] joy_out;
    truxton_turbo_gate u_gate(
        .clk(clk), .rst(rst), .frame_tick(frame_tick),
        .en(~blue), .osd_shown(1'b0),
        .joy_in(16'h0010), .joy_out(joy_out));

    always #5 clk = ~clk;

    task check(input expected, input [511:0] what);
        begin
            #1;
            if( blue !== expected ) begin
                errors = errors + 1;
                $display("FAIL %0s: blue=%b expected %b",
                         what, blue, expected);
            end
        end
    endtask

    task write_word(input [23:1] addr, input [7:0] data);
        begin
            @(negedge clk);
            cpu_a = addr; cpu_dout = data;
            ram_wr = 1; cpu_cen = 1;
            @(negedge clk);
            ram_wr = 0; cpu_cen = 0;
        end
    endtask

    task tick(input integer n);
        integer j;
        begin
            for( j = 0; j < n; j = j + 1 ) begin
                @(negedge clk); frame_tick = 1;
                @(negedge clk); frame_tick = 0;
            end
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);
        rst = 0;
        check(1'b0, "reset clears blue");

        // Weapon values 0 and 8: turbo stays armed.
        write_word(ACTIVE, 8'h00); check(1'b0, "weapon 0");
        write_word(ACTIVE, 8'h08); check(1'b0, "weapon 8");
        write_word(ACTIVE, 8'h0c); check(1'b0, "weapon 8 update");

        // Pending blue pickup alone must not suspend.
        write_word(PENDING, 8'h10); check(1'b0, "pending blue");

        // Delayed switch to blue: suspend.
        write_word(ACTIVE, 8'h10); check(1'b1, "blue active");
        write_word(ACTIVE, 8'h14); check(1'b1, "blue update");

        // Shot held steady while blue: no pulsing.
        tick(12);
        if( joy_out[4] !== 1'b1 ) begin
            errors = errors + 1;
            $display("FAIL blue equipped, Shot not steady");
        end

        // Immediate switch back to red on pickup: resume.
        write_word(ACTIVE, 8'h00); check(1'b0, "back to weapon 0");

        // Turbo pulses again (some frame in five is quiet).
        begin : pulse_check
            integer quiet;
            quiet = 0;
            for( i = 0; i < 10; i = i + 1 ) begin
                tick(1);
                #1;
                if( joy_out[4] === 1'b0 ) quiet = quiet + 1;
            end
            if( quiet == 0 ) begin
                errors = errors + 1;
                $display("FAIL turbo did not resume after blue");
            end
        end

        // Other addresses and en=0 never suspend.
        write_word(23'h040c22, 8'h10); check(1'b0, "other addr");
        en = 0;
        write_word(ACTIVE, 8'h10); check(1'b0, "en off");
        en = 1;
        write_word(ACTIVE, 8'h10); check(1'b1, "blue again");

        // Respawn template long write: pending then active 0.
        write_word(PENDING, 8'h00); check(1'b1, "template pending");
        write_word(ACTIVE, 8'h00);  check(1'b0, "template active");

        if( errors == 0 ) $display("PASS tb_truxton_blue");
        else $display("FAIL tb_truxton_blue: %0d errors", errors);
        $finish;
    end
endmodule
