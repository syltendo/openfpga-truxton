//============================================================================
// zerowing_flash -- Zero Wing red kill-flash filter (Syl, 2026-12-25).
//
// Both arcade sets flash the whole screen solid red for one frame
// every time an enemy is destroyed. The vblank routine (ROM
// 0x114) first copies the four scroll shadows to the BCU scroll
// block (0x480010, layer in address bits 3:2, Y on odd word
// addresses) with long writes, then, if the kill flag is set,
// executes ADDI.W #$8000,$480016 (ROM 0x188), or ADDI.W
// #$0680,$480016 (ROM 0x192) when the flip-screen flag is set.
// On the arcade board the scroll register reads back the shadow
// just copied -- layer 1 Y is 0xf880 in normal orientation,
// 0x7f00 flipped -- so the adds land as 0x7880 / 0x8580, the red
// half of the layer (MAME's toaplan1 notes give exactly those
// normal/red pairs). In this core the scroll block reads back as
// 0 (upstream behaviour), so the adds land as the absolute values
// 0x8000 / 0x0680, which still show the red half.
//
// That is why forcing bit 15 either way failed on hardware
// (2026-12-25): clearing it turned the 0xf880 shadow copy itself
// into 0x7880 (red background, starfield flash on a kill), and
// setting it left both the shadow and the 0x8000 flash write
// unchanged (no effect at all). The flash write has to be told
// apart from the shadow copy, not bit-flipped.
//
// So this filter remembers the layer 1 Y shadow: the shadow copy
// is the Y write that immediately follows the layer 1 X write in
// the vblank long-copy sequence, while the flash write is a
// standalone Y write of exactly 0x8000 (or 0x0680 flipped). When
// the persistent "Disable Red Flash" setting is on, a standalone
// flash write is replaced by the remembered shadow, so the layer
// never leaves the starfield half. Every other write -- shadow
// copies (even if a shadow ever equals a flash constant), other
// layers, X scroll, other games, setting off -- passes through
// unchanged, so the original behaviour is the default. The
// shadow is latched whether the setting is on or off, so
// toggling it mid-game works from the next kill. The setting
// rides free status bit 19 (like Turbo Shot on bit 13), so
// toggling it does not reboot the game.
//============================================================================
module zerowing_flash(
    input  wire        clk,
    input  wire        reset,
    input  wire        wr_en,         // scroll-block write strobe
    input  wire        disable_flash, // status[19], persistent
    input  wire [3:0]  pcb,           // 0 = Zero Wing
    input  wire [1:0]  layer,         // cpu_a[3:2] of the scroll write
    input  wire        is_y,          // cpu_a[1]: 1 = Y, 0 = X
    input  wire [15:0] scroll_value,  // cpu_dout
    output wire [15:0] filtered
);
reg  [15:0] shadow;
reg         shadow_valid;
reg         prev_l1_x;   // previous scroll write was layer 1 X

wire l1_y = (pcb == 4'd0) && (layer == 2'd1) && is_y;
wire flash_write = l1_y && !prev_l1_x &&
                   (scroll_value == 16'h8000 ||
                    scroll_value == 16'h0680);

assign filtered = (disable_flash && flash_write && shadow_valid)
                ? shadow
                : scroll_value;

always @(posedge clk) begin
    if (reset) begin
        shadow       <= 16'd0;
        shadow_valid <= 1'b0;
        prev_l1_x    <= 1'b0;
    end else if (wr_en) begin
        // Shadow copy: layer 1 Y right after layer 1 X.
        if (l1_y && prev_l1_x) begin
            shadow       <= scroll_value;
            shadow_valid <= 1'b1;
        end
        prev_l1_x <= (pcb == 4'd0) && (layer == 2'd1) && !is_y;
    end
end
endmodule
