`default_nettype none

module filter_biquad #(
    parameter DW     = 19,   // Data Width
    parameter CW     = 16,   // Coefficient Width
    parameter QSHIFT = 14    // coefficient fractional bits
) (
    input  wire                     clk,
    input  wire                     rst_n,     // active low, synchronous
    input  wire                     clr,       // soft clear of the register yang berisi coefisien
    input  wire                     valid,     // one pulse = one sample

    input  wire signed [DW-1:0]     x_in,
    output wire signed [DW-1:0]     y_out,

    input  wire signed [CW-1:0]     b0,
    input  wire signed [CW-1:0]     b1,
    input  wire signed [CW-1:0]     b2,
    input  wire signed [CW-1:0]     a1,
    input  wire signed [CW-1:0]     a2
);

    localparam PW   = DW + CW;        // 35
    localparam ACCW = DW + CW + 3;    // 38

    // delay registers
    reg signed [DW-1:0] x_curr, x_d1, x_d2;
    reg signed [DW-1:0] y_d1,   y_d2;

    // Multiply (combinational)
    wire signed [PW-1:0] mul_b0 = x_curr * b0;
    wire signed [PW-1:0] mul_b1 = x_d1   * b1;
    wire signed [PW-1:0] mul_b2 = x_d2   * b2;
    wire signed [PW-1:0] mul_a1 = -(y_d1 * a1);
    wire signed [PW-1:0] mul_a2 = -(y_d2 * a2);

    wire signed [ACCW-1:0] acc_sum = $signed(mul_b0) + $signed(mul_b1) + $signed(mul_b2) + $signed(mul_a1) + $signed(mul_a2);

    // Rounding
    /* Bulatkan dulu (+ROUND), geser untuk balikin ke skala normal (>>> QSHIFT), lalu cek. 
    kalau kelewat besar/kecil, mentokkan; kalau masih wajar, pakai apa adanya. */
    localparam signed [DW-1:0]   SAT_MAX   =  (1 <<< (DW-1)) - 1;   // +262143
    localparam signed [DW-1:0]   SAT_MIN   = -((1 <<< (DW-1)) - 1); // -262143
    localparam signed [ACCW-1:0] SAT_MAX_E =  (1 <<< (DW-1)) - 1;
    localparam signed [ACCW-1:0] SAT_MIN_E = -((1 <<< (DW-1)) - 1);
    localparam signed [ACCW-1:0] ROUND     =  1 <<< (QSHIFT-1);     // +8192

    wire signed [ACCW-1:0] acc_rnd = acc_sum + ROUND;
    wire signed [ACCW-1:0] acc_shf = acc_rnd >>> QSHIFT;

    wire signed [DW-1:0] y_next = (acc_shf > SAT_MAX_E) ? SAT_MAX :
                                  (acc_shf < SAT_MIN_E) ? SAT_MIN :
                                                          acc_shf[DW-1:0];

    always @(posedge clk) begin
        if (!rst_n || clr) begin
            x_curr <= {DW{1'b0}};
            x_d1   <= {DW{1'b0}};
            x_d2   <= {DW{1'b0}};
            y_d1   <= {DW{1'b0}};
            y_d2   <= {DW{1'b0}};
        end else if (valid) begin
            x_curr <= x_in;
            x_d1   <= x_curr;
            x_d2   <= x_d1;
            y_d1   <= y_next;
            y_d2   <= y_d1;
        end
    end

    assign y_out = y_d1;

endmodule
`default_nettype wire
