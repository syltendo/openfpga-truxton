// Behavioral replacement for rtl/mem/dual_port_ram.vhd (altsyncram wrapper),
// used by BOTH DUTs of the parity bench (see SIM.md).
//
// Fidelity targets the exact generic map found in dual_port_ram.vhd:
//   operation_mode                = BIDIR_DUAL_PORT
//   address/indata/wrcontrol regs = port A on CLOCK0 (clock_a),
//                                   port B on CLOCK1 (clock_b)
//   outdata_reg_a/b               = UNREGISTERED
//   read_during_write_mode_port_* = NEW_DATA_NO_NBE_READ
//   power_up_uninitialized        = "FALSE"  (memory powers up zeroed)
// Unconnected ports (several instances leave port B open) read as 0 in the
// simulator's 2-state world; the VHDL entity gives them the same defaults.
module dual_port_ram #(
    parameter LEN        = 1024,
    parameter DATA_WIDTH = 8
)(
    input  wire                   clock_a,
    input  wire [$clog2(LEN)-1:0] address_a,
    input  wire [DATA_WIDTH-1:0]  data_a,
    output wire [DATA_WIDTH-1:0]  q_a,
    input  wire                   wren_a,
    input  wire                   clock_b,
    input  wire [$clog2(LEN)-1:0] address_b,
    input  wire [DATA_WIDTH-1:0]  data_b,
    output wire [DATA_WIDTH-1:0]  q_b,
    input  wire                   wren_b
);
    reg [DATA_WIDTH-1:0]  mem [0:LEN-1];
    reg [$clog2(LEN)-1:0] addr_a_q, addr_b_q;

    always @(posedge clock_a) begin
        addr_a_q <= address_a;
        if (wren_a) mem[address_a] <= data_a;
    end
    always @(posedge clock_b) begin
        addr_b_q <= address_b;
        if (wren_b) mem[address_b] <= data_b;
    end

    // Unregistered outputs read the registered address; because mem[] is a
    // shared array re-evaluated after writes settle, a same-address write by
    // either port in the same cycle shows the NEW data (NEW_DATA_NO_NBE_READ).
    assign q_a = mem[addr_a_q];
    assign q_b = mem[addr_b_q];
endmodule
