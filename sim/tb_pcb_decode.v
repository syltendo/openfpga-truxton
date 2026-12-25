// tb_pcb_decode -- unit check: MOD bits 7:4 select the PCB id
// (0 Zero Wing, 1 Out Zone conv, 2 Out Zone, 3 Hellfire, 4 Truxton,
// 5 Fire Shark, 6 Vimana reserved, 7 Rally Bike reserved,
// 8 Demon's World), and the vertical/xor bits 0/2 do not disturb it.
`timescale 1ns/1ps
module tb_pcb_decode;
reg  [17:0] core_mod;
wire [ 3:0] pcb;
wire        prog_rdy, core_reset, dl, wr, turbo_68k, swap, scroll, s19;
wire [24:0] addr;
wire [ 7:0] dout, sw0, sw1, sw2;
wire [15:0] index, joy0, joy1;
wire [ 1:0] vol;
wire [ 3:0] hs_o, vs_o, hs_w, vs_w;

truxton_adapter dut(
    .base_ioctl_addr(26'd0), .base_ioctl_dout(8'd0),
    .base_ioctl_wr(1'b0), .base_ioctl_rom(1'b0),
    .base_ioctl_ram(1'b0), .base_ioctl_cart(1'b0),
    .base_ioctl_lock(1'b0), .base_ioctl_cheat(1'b0),
    .base_rst_req(1'b0), .dipsw(32'h00000001), .status(64'd0),
    .core_mod(core_mod),
    .joystick1(16'd0), .joystick2(16'd0),
    .but_start(4'd0), .but_coin(4'd0), .sdram_ack(1'b0),
    .prog_rdy(prog_rdy), .core_reset(core_reset),
    .core_ioctl_download(dl), .core_ioctl_wr(wr),
    .core_ioctl_addr(addr), .core_ioctl_dout(dout),
    .core_ioctl_index(index), .joy0(joy0), .joy1(joy1),
    .sw0(sw0), .sw1(sw1), .sw2(sw2), .pcb(pcb),
    .turbo_68k(turbo_68k), .opl2_volume(vol),
    .swap_p1p2(swap), .scroll_debug(scroll), .status19(s19),
    .hs_offset(hs_o), .vs_offset(vs_o),
    .hs_width(hs_w), .vs_width(vs_w)
);

integer errors;
task check(input [7:0] mod_low, input [3:0] want);
    begin
        core_mod = {10'd0, mod_low};
        #1;
        if (pcb !== want) begin
            errors = errors + 1;
            $display("FAIL mod_low=%h pcb=%0d want %0d", mod_low, pcb, want);
        end
    end
endtask

initial begin
    errors = 0;
    check(8'h45, 4'd4);  // Truxton instance MOD low byte
    check(8'h25, 4'd2);  // Out Zone instance MOD low byte
    check(8'h05, 4'd0);  // Zero Wing shape (horizontal later)
    check(8'h15, 4'd1);  // Out Zone conversion
    check(8'h30, 4'd3);  // Hellfire instance MOD low byte
    check(8'h55, 4'd5);  // Fire Shark instance MOD low byte
    check(8'h65, 4'd6);  // Vimana reserved id, vertical shape
    check(8'h70, 4'd7);  // Rally Bike reserved id, horizontal shape
    check(8'h80, 4'd8);  // Demon's World instance MOD low byte
    check(8'h85, 4'd8);  // vertical/xor bits do not disturb id 8
    check(8'h40, 4'd4);  // pcb bits alone, no vertical/xor
    if (errors == 0) $display("PASS tb_pcb_decode");
    else             $display("FAIL tb_pcb_decode %0d errors", errors);
    $finish;
end
endmodule
