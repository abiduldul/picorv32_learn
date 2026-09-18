`default_nettype none
//
// filter_core.v
//
// Register bank + two cascaded biquad sections.
//
// CORRECTED ARCHITECTURE (per advisor feedback): the sample data path is
// direct hardware, exactly like the original adjipangestu7 design -- UART RX
// drives the filter's `valid`/`x_in` directly, and the filter's `y_out` feeds
// UART TX directly.  The CPU and AXI bus are NOT in that path at all.
//
// AXI is used for exactly one thing: writing/reading the coefficient
// registers, so a C program can select LP/HP/BP/BS and cutoff at boot
// instead of the original's physical `sw` switches.  There is no DATA_IN /
// DATA_OUT on the AXI side any more -- pushing samples through software was
// the wrong architecture (that was last iteration's mistake) and has been
// removed.
//
// Register map (byte offsets from the peripheral base), AXI side only:
//
//   0x00  CTRL      W    bit0 = clear delay line (self-clearing)
//   0x04  STATUS    R    bit0 = coefficients written since reset

//   0x10  S1_B0     W  \
//   0x14  S1_B1     W   |
//   0x18  S1_B2     W   |  stage 1 coefficients, Q2.14, signed 16-bit
//   0x1C  S1_A1     W   |
//   0x20  S1_A2     W  /

//   0x24  S2_B0     W  \
//   0x28  S2_B1     W   |
//   0x2C  S2_B2     W   |  stage 2 coefficients
//   0x30  S2_A1     W   |
//   0x34  S2_A2     W  /

//   0x38  ID        R    0xF1170001, for a cheap "is the bus alive" check
//
// Reset defaults to a pass-through (H(z) = 1) in both stages, so the filter
// is transparent until software loads a coefficient set.
//
module filter_core #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter DW         = 19,
    parameter CW         = 16,
    parameter QSHIFT     = 14
) (
    input  wire                         iCLK,
    input  wire                         iRST,      // active low

    /* ---- AXI side: coefficient configuration only ---- */
    input  wire                         w_REQ,
    input  wire                         r_REQ,
    input  wire [ADDR_WIDTH-1:0]        w_ADDR,
    input  wire [ADDR_WIDTH-1:0]        r_ADDR,
    input  wire [DATA_WIDTH-1:0]        w_DATA,
    output reg  [DATA_WIDTH-1:0]        r_DATA,

    /* ---- hardware side: the real sample data path ----
     * Driven directly by UART RX / UART TX glue in picorv32_soc.v. Not
     * touched by the CPU per-sample -- this is what makes the filter run
     * continuously and independently of software once coefficients are
     * loaded, exactly like the original design's UART<->filter wiring. */
    input  wire                         ext_valid,   // one pulse = one sample in
    input  wire signed [15:0]           ext_x_in,
    output wire signed [15:0]           ext_y_out
);

    localparam [7:0] REG_CTRL     = 8'h00;
    localparam [7:0] REG_STATUS   = 8'h04;
    localparam [7:0] REG_S1_B0    = 8'h10;
    localparam [7:0] REG_S1_B1    = 8'h14;
    localparam [7:0] REG_S1_B2    = 8'h18;
    localparam [7:0] REG_S1_A1    = 8'h1C;
    localparam [7:0] REG_S1_A2    = 8'h20;
    localparam [7:0] REG_S2_B0    = 8'h24;
    localparam [7:0] REG_S2_B1    = 8'h28;
    localparam [7:0] REG_S2_B2    = 8'h2C;
    localparam [7:0] REG_S2_A1    = 8'h30;
    localparam [7:0] REG_S2_A2    = 8'h34;
    localparam [7:0] REG_ID       = 8'h38;

    localparam [31:0] ID_VALUE    = 32'hF117_0001;
    localparam signed [CW-1:0] COEFF_ONE = 1 <<< QSHIFT;   // 1.0 in Q2.14

    wire [7:0] w_off = w_ADDR[7:0];
    wire [7:0] r_off = r_ADDR[7:0];

    /* coefficient registers -- the only thing AXI ever touches */
    reg signed [CW-1:0] s1_b0, s1_b1, s1_b2, s1_a1, s1_a2;
    reg signed [CW-1:0] s2_b0, s2_b1, s2_b2, s2_a1, s2_a2;

    reg clr;
    reg coeff_dirty;

    wire signed [DW-1:0] x_ext_wide = {{(DW-16){ext_x_in[15]}}, ext_x_in};  // sign-extend 16->19
    wire signed [DW-1:0] stage1_out;
    wire signed [DW-1:0] stage2_out;

    filter_biquad #(.DW(DW), .CW(CW), .QSHIFT(QSHIFT)) stage1 (
        .clk(iCLK), .rst_n(iRST), .clr(clr), .valid(ext_valid),
        .x_in(x_ext_wide), .y_out(stage1_out),
        .b0(s1_b0), .b1(s1_b1), .b2(s1_b2), .a1(s1_a1), .a2(s1_a2)
    );

    filter_biquad #(.DW(DW), .CW(CW), .QSHIFT(QSHIFT)) stage2 (
        .clk(iCLK), .rst_n(iRST), .clr(clr), .valid(ext_valid),
        .x_in(stage1_out), .y_out(stage2_out),
        .b0(s2_b0), .b1(s2_b1), .b2(s2_b2), .a1(s2_a1), .a2(s2_a2)
    );

    /* saturate to 16 bits on the way out to UART TX */
    wire signed [15:0] y_sat = (stage2_out >  19'sd32767) ?  16'sd32767 :
                               (stage2_out < -19'sd32767) ? -16'sd32767 :
                                                            stage2_out[15:0];
    assign ext_y_out = y_sat;

    /* ---- AXI writes: coefficients and CTRL only ---- */
    always @(posedge iCLK) begin
        if (!iRST) begin
            s1_b0 <= COEFF_ONE; s1_b1 <= 0; s1_b2 <= 0; s1_a1 <= 0; s1_a2 <= 0;
            s2_b0 <= COEFF_ONE; s2_b1 <= 0; s2_b2 <= 0; s2_a1 <= 0; s2_a2 <= 0;
            clr         <= 1'b0;
            coeff_dirty <= 1'b0;
        end else begin
            clr <= 1'b0;   // one-cycle pulse

            if (w_REQ) begin
                case (w_off)
                    REG_CTRL:  clr <= w_DATA[0];
                    REG_S1_B0: begin s1_b0 <= w_DATA[CW-1:0]; coeff_dirty <= 1'b1; end
                    REG_S1_B1: begin s1_b1 <= w_DATA[CW-1:0]; coeff_dirty <= 1'b1; end
                    REG_S1_B2: begin s1_b2 <= w_DATA[CW-1:0]; coeff_dirty <= 1'b1; end
                    REG_S1_A1: begin s1_a1 <= w_DATA[CW-1:0]; coeff_dirty <= 1'b1; end
                    REG_S1_A2: begin s1_a2 <= w_DATA[CW-1:0]; coeff_dirty <= 1'b1; end
                    REG_S2_B0: begin s2_b0 <= w_DATA[CW-1:0]; coeff_dirty <= 1'b1; end
                    REG_S2_B1: begin s2_b1 <= w_DATA[CW-1:0]; coeff_dirty <= 1'b1; end
                    REG_S2_B2: begin s2_b2 <= w_DATA[CW-1:0]; coeff_dirty <= 1'b1; end
                    REG_S2_A1: begin s2_a1 <= w_DATA[CW-1:0]; coeff_dirty <= 1'b1; end
                    REG_S2_A2: begin s2_a2 <= w_DATA[CW-1:0]; coeff_dirty <= 1'b1; end
                    default: ;
                endcase
            end
        end
    end

    /* ---- AXI reads: coefficients, STATUS, ID ---- */
    always @(*) begin
        case (r_off)
            REG_STATUS: r_DATA = {31'd0, coeff_dirty};
            REG_ID:     r_DATA = ID_VALUE;
            REG_S1_B0:  r_DATA = {{16{s1_b0[15]}}, s1_b0};
            REG_S1_B1:  r_DATA = {{16{s1_b1[15]}}, s1_b1};
            REG_S1_B2:  r_DATA = {{16{s1_b2[15]}}, s1_b2};
            REG_S1_A1:  r_DATA = {{16{s1_a1[15]}}, s1_a1};
            REG_S1_A2:  r_DATA = {{16{s1_a2[15]}}, s1_a2};
            REG_S2_B0:  r_DATA = {{16{s2_b0[15]}}, s2_b0};
            REG_S2_B1:  r_DATA = {{16{s2_b1[15]}}, s2_b1};
            REG_S2_B2:  r_DATA = {{16{s2_b2[15]}}, s2_b2};
            REG_S2_A1:  r_DATA = {{16{s2_a1[15]}}, s2_a1};
            REG_S2_A2:  r_DATA = {{16{s2_a2[15]}}, s2_a2};
            default:    r_DATA = 32'h0000_0000;
        endcase
    end

endmodule
`default_nettype wire