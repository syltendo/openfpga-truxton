//============================================================================
// zerowing_flash -- Zero Wing red kill-flash filter (Syl, 2026-12-25).
//
// Both arcade sets flash the whole screen solid red for one frame
// every time an enemy is destroyed: the vblank routine at ROM
// 0x186 executes ADDI.W #$8000,$480016, adding 0x8000 to layer 1's
// vertical scroll register (BCU scroll block 0x480010, layer in
// address bits 3:2, Y on odd word addresses), which shows the half
// of the layer the game filled with red. The next frame writes the
// normal scroll value again (the alternate path at 0x192 adds
// 0x0680 instead).
//
// When the persistent "Disable Red Flash" setting is on, this
// filter clears bit 15 of layer 1 Y-scroll writes on Zero Wing
// (pcb 0) only, so the flash write lands as the un-flashed scroll
// value and the red half is never shown. Every other write --
// other layers, X scroll, other games, setting off -- passes
// through unchanged, so the original behaviour is the default.
// The setting rides free status bit 19 (like Turbo Shot on bit
// 13), so toggling it does not reboot the game.
//============================================================================
module zerowing_flash(
    input  wire        disable_flash, // status[19], persistent
    input  wire [3:0]  pcb,           // 0 = Zero Wing
    input  wire [1:0]  layer,         // cpu_a[3:2] of the scroll write
    input  wire        is_y,          // cpu_a[1]: 1 = Y, 0 = X
    input  wire [15:0] scroll_value,  // cpu_dout
    output wire [15:0] filtered
);
assign filtered = (disable_flash && pcb == 4'd0 &&
                   layer == 2'd1 && is_y)
                ? {1'b0, scroll_value[14:0]}
                : scroll_value;
endmodule
