//============================================================================
// zerowing_flash -- Zero Wing red kill-flash filter (Syl, 2026-12-25).
//
// Both arcade sets flash the whole screen solid red for one frame
// every time an enemy is destroyed. The vblank routine copies the
// scroll shadows to the BCU scroll block (0x480010, layer in
// address bits 3:2, Y on odd word addresses), then, on a kill,
// executes ADDI.W #$8000,$480016 at ROM 0x186 and ADDI.W
// #$0680,$480016 at 0x190 on the restore frame. The scroll
// register reads back as 0 in this core, so those writes land as
// the absolute values 0x8000 and 0x0680.
//
// Hardware test 2026-12-25 proved the polarity: the normal
// layer 1 Y shadow has bit 15 set (the starfield half), and the
// red half is the one with bit 15 clear -- the 0x0680 restore
// write is the red frame. The first version of this filter
// cleared bit 15 and inverted the effect exactly (red background,
// starfield flash on a kill).
//
// When the persistent "Disable Red Flash" setting is on, this
// filter sets bit 15 of layer 1 Y-scroll writes on Zero Wing
// (pcb 0) only, so the restore write lands as 0x8680, the normal
// shadow value, and the red half is never shown. Every other
// write -- other layers, X scroll, other games, setting off --
// passes through unchanged, so the original behaviour is the
// default. The setting rides free status bit 19 (like Turbo Shot
// on bit 13), so toggling it does not reboot the game.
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
                ? {1'b1, scroll_value[14:0]}
                : scroll_value;
endmodule
