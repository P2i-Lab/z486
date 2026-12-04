//
// DSP Multiplier
// 32x32 signed/unsigned multiplier built from FPGA DSP blocks
//
module dsp_mul (
    input               clk,
    input               reset_n,

    // Control
    input               start,          // Start multiplication
`ifdef P2I_CORE_FAST
    input               fast,           // P2i Lab (fmul): this start is FMUL_GO's (no done pulse)
`endif
    input        [1:0]  op_size,        // 0=byte, 1=word, 2=dword
    input               is_signed,      // IMUL vs MUL

    // Operands
    input        [31:0] multiplicand,   // MULTMP
    input        [31:0] multiplier,     // TMPB

    // Result - positioned for z486 compatibility
    output reg   [63:0] product,        // Full 64-bit result
    output              done,           // Result valid for this cycle
`ifdef P2I_CORE_FAST
    output       [31:0] lo32,           // P2i Lab (fmul): 32-bit low product, in the start cycle
    output       [63:0] sum2,           // P2i Lab (fmul): 32-bit product, from the next cycle
`endif
    output reg          active          // Multiplication in progress (only for 32-bit)
);

    wire [15:0] Alo = multiplicand[15:0];
    wire [15:0] Ahi = multiplicand[31:16];
    wire [15:0] Blo = multiplier[15:0];
    wire [15:0] Bhi = multiplier[31:16];

    // Lower halves are always zero-extended (they represent positive values)
    // Upper halves are sign-extended only for signed multiplication
    wire signed [16:0] Alo_s = {1'b0, Alo};  // Always positive
    wire signed [16:0] Blo_s = {1'b0, Blo};  // Always positive
    wire signed [16:0] Ahi_s = is_signed ? {Ahi[15], Ahi} : {1'b0, Ahi};
    wire signed [16:0] Bhi_s = is_signed ? {Bhi[15], Bhi} : {1'b0, Bhi};

    // DSP multiplication
    wire signed [33:0] p0 = Alo_s * Blo_s;  // Always positive (both inputs positive)
    wire signed [33:0] p1 = Alo_s * Bhi_s;  // Sign depends on Bhi
    wire signed [33:0] p2 = Ahi_s * Blo_s;  // Sign depends on Ahi
    wire signed [33:0] p3 = Ahi_s * Bhi_s;  // Sign depends on both

    // 8-bit: sign-extend to 17 bits
    wire signed [16:0] a8_s = is_signed ? {{9{multiplicand[7]}}, multiplicand[7:0]}
                                        : {9'b0, multiplicand[7:0]};
    wire signed [16:0] b8_s = is_signed ? {{9{multiplier[7]}}, multiplier[7:0]}
                                        : {9'b0, multiplier[7:0]};
    wire signed [33:0] p8 = a8_s * b8_s;

    // 16-bit: sign-extend to 17 bits
    wire signed [16:0] a16_s = is_signed ? {multiplicand[15], multiplicand[15:0]}
                                         : {1'b0, multiplicand[15:0]};
    wire signed [16:0] b16_s = is_signed ? {multiplier[15], multiplier[15:0]}
                                         : {1'b0, multiplier[15:0]};
    wire signed [33:0] p16 = a16_s * b16_s;

    // 32-bit: the four partial products are summed in two stages, each a
    // DSP multiply plus one 64-bit add: the start cycle forms the low pair
    // (p0 + p1 << 16) and the high pair (p2 << 16 + p3 << 32), the next cycle
    // adds them.
    reg [1:0] cycle_count;
    reg [63:0] acc;
    reg [63:0] part_lo;
    reg [63:0] part_hi;

    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            cycle_count <= 2'd0;
            acc <= 64'd0;
            part_lo <= 64'd0;
            part_hi <= 64'd0;
            active <= 1'b0;
        end else if (start && cycle_count == 2'd0 && op_size == 2'd2) begin
            part_lo <= {32'd0, p0[31:0]} + {{16{p1[33]}}, p1, 16'b0};
            part_hi <= {{16{p2[33]}}, p2, 16'b0} + {p3[31:0], 32'b0};
            cycle_count <= 2'd1;
            active <= 1'b1;
        end else if (cycle_count == 2'd1) begin
            acc <= part_lo + part_hi;
            cycle_count <= 2'd0;
            active <= 1'b0;
        end
    end

`ifdef P2I_CORE_FAST
    // P2i Lab (fmul, the Fast core, 2026-12-05): the fast IMUL / MUL routines (mul_div.sv,
    // FMUL_GO) start the multiplier once and take the product without waiting for done:
    //   lo32  the low 32 bits of the 32-bit product in the start cycle, from the partial
    //         products (p1 and p2 reach the low half with their low 16 bits only, whatever
    //         their sign);
    //   sum2  the full 32-bit product from the cycle after the start (part_lo + part_hi, the
    //         sum acc takes only at the end of that cycle); it stays equal to acc until the
    //         next 32-bit start.
    // fast_r marks a 32-bit pipeline started by FMUL_GO: it raises no done pulse (below).
    reg fast_r;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            fast_r <= 1'b0;
        else if (start && cycle_count == 2'd0 && op_size == 2'd2)
            fast_r <= fast;
    end
    wire [15:0] lo32_hi = p0[31:16] + p1[15:0] + p2[15:0];
    assign lo32 = {lo32_hi, p0[15:0]};
    assign sum2 = part_lo + part_hi;
    // synthesis translate_off
    // P2I FMUL BUSY: FMUL_GO only with the 32-bit pipeline idle (cycle_count 0); a start in its
    // second cycle would be dropped (the start branch above needs cycle_count 0).
    always @(posedge clk)
        if (reset_n && fast && (cycle_count != 2'd0))
            $fatal(1, "P2I FMUL BUSY: FMUL_GO with cycle_count %0d (op_size %0d)",
                   cycle_count, op_size);
    // synthesis translate_on
`endif

    reg done_r;
    always_ff @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            done_r <= 1'b0;
        end else begin
            // Done pulses high when:
            // - 8/16-bit: one cycle after start
            // - 32-bit: one cycle after the two partial sums are added
`ifdef P2I_CORE_FAST
            // P2i Lab (fmul): never for FMUL_GO's start (fast, fast_r). Its routine does not wait
            // for done, and the pulse can come after the successor's instr_start: mul_div's
            // dsp_completed would then block that instruction's own IMUL3 / IMUL4 repeat (AAD's).
            done_r <= (start && !fast && op_size != 2'd2) || (cycle_count == 2'd1 && !fast_r);
`else
            done_r <= (start && op_size != 2'd2) || (cycle_count == 2'd1);
`endif
        end
    end

    assign done = done_r;

    // The original shift-and-add positions results as:
    //   8-bit:  bits [39:24] contain the 16-bit product (upper in [39:32], lower in [31:24])
    //   16-bit: bits [47:16] contain the 32-bit product (upper in [47:32], lower in [31:16])
    //   32-bit: bits [63:0] contain the 64-bit product (upper in [63:32], lower in [31:0])
    always_comb begin
        case (op_size)
            2'd0: begin  // 8-bit
                // p8[15:0] contains the 16-bit product
                product = {24'b0, p8[15:8], p8[7:0], 24'b0};
            end
            2'd1: begin  // 16-bit
                // p16[31:0] contains the 32-bit product
                product = {16'b0, p16[31:16], p16[15:0], 16'b0};
            end
            default: begin  // 32-bit
                // acc contains the 64-bit product (valid when done)
                product = acc;
            end
        endcase
    end

endmodule
