// Behavioral SDRAM chip model for the parity bench (see SIM.md).
// Sits behind the REAL sdram.vhd controller (GHDL netlist) in both DUTs.
//
// The controller (sdram.vhd, CLK_FREQ=70.0) uses: CAS latency 2, burst
// length 2 (sequential), auto-precharge on every READ/WRITE (A10=1), one
// ACTIVE per access. This model decodes the commands on the chip pins,
// remembers the open row per bank, and:
//   WRITE: captures DQ at the command edge (high half) and at the next
//          edge (low half) into mem[{bank,row,col}] / mem[{bank,row,col+1}].
//   READ : drives DQ with mem[{bank,row,col}] starting 2 edges after the
//          READ command edge, then mem[{bank,row,col+1}] for one more
//          cycle -- exactly when the controller latches them
//          (first_word at READ wait_counter=2, read_done at 3).
//   LOAD MODE / PRECHARGE / AUTO REFRESH / NOP / DESELECT: no-ops.
// DQM pins are tied to 0 (enabled) by the controller and ignored here.
module sdram_chip_model(
    input  wire        clk,
    input  wire        cke,
    input  wire [12:0] a,
    input  wire [1:0]  ba,
    input  wire        cs_n,
    input  wire        ras_n,
    input  wire        cas_n,
    input  wire        we_n,
    input  wire        dqml,
    input  wire        dqmh,
    inout  wire [15:0] dq
);
    reg [15:0] mem [0:16777215];           // {bank,row,col} = 24-bit word addr
    reg [12:0] row_open [0:3];

    wire [3:0] cmd = {cs_n, ras_n, cas_n, we_n};
    localparam CMD_LOAD_MODE = 4'b0000,
               CMD_REFRESH   = 4'b0001,
               CMD_PRECHARGE = 4'b0010,
               CMD_ACTIVE    = 4'b0011,
               CMD_WRITE     = 4'b0100,
               CMD_READ      = 4'b0101,
               CMD_NOP       = 4'b0111;

    reg [15:0] dq_out;
    reg        dq_en;
    reg [15:0] q0d, q1d;
    reg        q0v, q1v;
    reg        wr_second;
    reg [23:0] wr_idx;

    wire [23:0] rd_idx = {ba, row_open[ba], a[8:0]};

    assign dq = dq_en ? dq_out : 16'hzzzz;

    initial begin
        dq_en = 0; q0v = 0; q1v = 0; wr_second = 0;
    end

    always @(posedge clk) begin
        // read-data output pipeline: q0 is driven starting at this edge,
        // q1 starting at the next one.
        dq_out <= q0d;
        dq_en  <= q0v;
        q0d    <= q1d;
        q0v    <= q1v;
        q1v    <= 1'b0;

        if (wr_second) begin
            mem[wr_idx + 1] <= dq;
            wr_second <= 1'b0;
        end

        if (cke) begin
            case (cmd)
                CMD_ACTIVE: row_open[ba] <= a;
                CMD_READ: begin
                    q0d <= mem[rd_idx];
                    q0v <= 1'b1;
                    q1d <= mem[rd_idx + 1];
                    q1v <= 1'b1;
                end
                CMD_WRITE: begin
                    mem[rd_idx] <= dq;
                    wr_idx      <= rd_idx;
                    wr_second   <= 1'b1;
                end
                default: ;
            endcase
        end
    end
endmodule
