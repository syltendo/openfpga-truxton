// IOCTL pump for the parity bench: plays the MiSTer HPS download protocol
// autonomously on clk_sys, IDENTICALLY for both DUTs (see SIM.md).
//
// Scenario (matching the Truxton MRA, in order):
//   1. one write, index 1   : pcb = 4 (Truxton)
//   2. three writes, index 254: sw[0]=0x01, sw[1]=0x00, sw[2]=0x00 (MRA DIP
//      defaults; the sw[] write guard !ioctl_addr[24:3] means addr 0,1,2)
//   3. download, index 0    : truxton.rom streamed byte by byte in file
//      order, ioctl_addr = byte address, one ioctl_wr pulse per byte.
//      Bytes are assembled MSB-first into 32-bit words by the DUT's
//      download_buffer. After the 4th byte of each word the pump FREEZES
//      ioctl_addr/ioctl_dout and waits for the SDRAM controller's ack
//      pulse before presenting the next byte (Mission 3 section 3.2: the
//      write path has no host handshake; this rule covers the whole file,
//      including the sound-ROM tail which is also written to SDRAM).
//
// The ack is observed through the absolute hierarchical reference
// tb_parity.dut.sdram_ack -- the DUT instance is named `dut` and its ack
// net `sdram_ack` in BOTH benches (in emu it is the internal net; in the
// extract bench it is the test-top net between controller and core).
// Simulation only: on real hardware the adapter receives ack as a port.
module ioctl_pump #(
`ifdef ROM_BYTES_DEF
    parameter ROM_BYTES   = `ROM_BYTES_DEF,
`elsif DEMONSWORLD
    parameter ROM_BYTES   = 2134016,   // 0x209000 incl. DSP ROM
`else
    parameter ROM_BYTES   = 2117632,   // 0x204000
`endif
    parameter START_DELAY = 4096       // clk_sys cycles before session 1
)(
    input  wire        clk,
    output reg         ioctl_download,
    output reg         ioctl_wr,
    output reg  [26:0] ioctl_addr,
    output reg  [15:0] ioctl_dout,
    output reg  [15:0] ioctl_index,
    output reg         done
);
    wire sdram_ack = tb_parity.dut.sdram_ack;

    reg [7:0] rom [0:ROM_BYTES-1];
`ifdef GAME_HEX
    initial $readmemh("game.hex", rom);
`elsif DEMONSWORLD
    initial $readmemh("demonwld.hex", rom);
`else
    initial $readmemh("truxton.hex", rom);
`endif

    localparam S_DELAY = 0, S_BYTE = 1, S_GAP = 2, S_ACK = 3, S_DGAP = 4, S_DONE = 5;
    reg [2:0]  state;
    reg [31:0] delay_cnt;
    reg [1:0]  phase;        // 0 = pcb, 1 = sw, 2 = rom
    reg [26:0] byte_cnt;     // byte index within the phase
    reg [4:0]  gap_cnt;

    // number of bytes in the current phase
    wire [26:0] phase_len = (phase == 0) ? 27'd1 :
                            (phase == 1) ? 27'd3 : ROM_BYTES[26:0];
`ifdef DEMONSWORLD
    // pcb 8; DSWA=00 DSWB=00 TJUMP=01 (Set 1 Territory Toaplan)
    wire [7:0] cur_byte = (phase == 0) ? 8'h08 :
                          (phase == 1) ? (byte_cnt == 2 ? 8'h01 : 8'h00) :
                                         rom[byte_cnt];
`elsif PUMP_PCB
    // Generic game (Zero Wing Start Stage bench, 2026-12-26):
    // -DPUMP_PCB=0 -DPUMP_SW0=0 -DPUMP_SW1=0 -DPUMP_SW2=0 with
    // -DGAME_HEX -DROM_BYTES_DEF=<bytes> and game.hex.
    wire [7:0] cur_byte = (phase == 0) ? `PUMP_PCB :
                          (phase == 1) ? (byte_cnt == 0 ? `PUMP_SW0 :
                                          byte_cnt == 1 ? `PUMP_SW1 :
                                                          `PUMP_SW2) :
                                         rom[byte_cnt];
`else
    wire [7:0] cur_byte = (phase == 0) ? 8'h04 :
                          (phase == 1) ? (byte_cnt == 0 ? 8'h01 : 8'h00) :
                                         rom[byte_cnt];
`endif
    wire last_byte = (byte_cnt == phase_len - 1);

    initial begin
        state = S_DELAY; delay_cnt = 0; phase = 0; byte_cnt = 0; gap_cnt = 0;
        ioctl_download = 0; ioctl_wr = 0; ioctl_addr = 0; ioctl_dout = 0;
        ioctl_index = 0; done = 0;
    end

    always @(posedge clk) begin
        case (state)
            S_DELAY: begin
                if (delay_cnt == START_DELAY) begin
                    delay_cnt <= 0;
                    state <= S_BYTE;
                end else
                    delay_cnt <= delay_cnt + 1'b1;
            end
            S_BYTE: begin
                ioctl_download <= 1'b1;
                ioctl_index    <= (phase == 0) ? 16'd1 :
                                  (phase == 1) ? 16'd254 : 16'd0;
                ioctl_addr     <= (phase == 2) ? byte_cnt : {24'b0, byte_cnt[2:0]};
                ioctl_dout     <= {8'b0, cur_byte};
                ioctl_wr       <= 1'b1;
                state          <= S_GAP;
            end
            S_GAP: begin
                ioctl_wr <= 1'b0;
                if (phase == 2 && byte_cnt[1:0] == 2'b11)
                    state <= S_ACK;                    // freeze until ack
                else if (last_byte) begin
                    gap_cnt <= 0;
                    state <= S_DGAP;
                end else begin
                    byte_cnt <= byte_cnt + 1'b1;
                    state <= S_BYTE;
                end
            end
            S_ACK: begin
                // ioctl_addr / ioctl_dout stay frozen (regs untouched).
                if (sdram_ack) begin
                    if (last_byte) begin
                        gap_cnt <= 0;
                        state <= S_DGAP;
                    end else begin
                        byte_cnt <= byte_cnt + 1'b1;
                        state <= S_BYTE;
                    end
                end
            end
            S_DGAP: begin
                ioctl_download <= 1'b0;
                if (gap_cnt == 16) begin
                    gap_cnt  <= 0;
                    byte_cnt <= 0;
                    if (phase == 2) begin
                        done  <= 1'b1;
                        state <= S_DONE;
                    end else begin
                        phase <= phase + 1'b1;
                        state <= S_BYTE;
                    end
                end else
                    gap_cnt <= gap_cnt + 1'b1;
            end
            S_DONE: begin
                ioctl_download <= 1'b0;
                ioctl_wr       <= 1'b0;
            end
            default: state <= S_DELAY;
        endcase
    end
endmodule
