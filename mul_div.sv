//
// Multiply/Divide Unit
// Microcode-driven integer multiply and non-restoring divide
//
module mul_div
    import z486_pkg::*;
(
    input  logic        clk,
    input  logic        reset_n,
    input  logic        exec,               // Execute current mul/div micro-op
    input  logic        instr_start,        // Clear per-instruction DSP completion
    input  logic        repeat_active,      // Sequencer is repeating multiply step
`ifdef P2I_CORE_FAST
    input  logic [4:0]  cnt,              // P2i Lab (div2): COUNTR
    output logic        div_dbl,          // P2i Lab (div2): this clock's step makes two bits
`endif
    input  logic [6:0]  aluop,
    input  logic [6:0]  dest,
    input  logic [1:0]  op_size,
    input  logic        is_signed_mul,
    input  logic [31:0] sigma,
    input  logic [31:0] tmpb,
    input  logic [31:0] tmpd,
    input  logic [31:0] dest_value,

    output logic [31:0] result,
    output logic        sigma_write,        // Private datapath writes SIGMA
    output logic [31:0] sigma_value,
    output logic        tmpb_write,         // Private datapath writes TMPB
    output logic [31:0] tmpb_value,
    output logic        counter_early_exit, // DSP completion terminates repeat loop
    output logic        div_overflow,
    output logic        div_overflow_ns,      // P2i Lab (seqtgt): the same if the word runs
    output logic        div_quotient_zero,
    output logic [5:0]  div_flags,          // {OF,SF,ZF,AF,PF,CF} of the last divide step
    output logic        mul_flag_overflow,
`ifdef P2I_CORE_FAST
    output logic [31:0] fmul_sigma_value,   // P2i Lab (fmul): SIGMA's value at FMUL_GO / F6-F7's flag word
`endif
    output logic        imul_product_overflow // high product != sign of the low product
);

localparam logic DIV_OP_MASK   = 1'b0;
localparam logic DIV_OP_NEGATE = 1'b1;

logic [31:0] divtmp;
logic [31:0] multmp;
logic [31:0] result_r;
logic        div_r_nonneg;
logic        idiv_dividend_neg;
logic        idiv_divisor_neg;
logic        div_first_cycle;

logic [31:0] div_iter_q_next;
logic [31:0] div_iter_r_next;
logic        div_iter_r_nonneg_next;
logic [5:0]  div_iter_flags_next;
logic [5:0]  div_flags_r;
assign div_flags = div_flags_r;
logic [31:0] div_divisor_masked;
logic [31:0] div_divisor_abs;
logic        div_dividend_neg;
logic        div_divisor_neg;
logic [31:0] prediv_q_in;
logic [31:0] prediv_r_in;

logic        d2_sel, d2_nn;                          // P2i Lab (div2): this clock's step makes two bits; the remainder's sign behind it
logic [31:0] d2_q, d2_r;                             // the quotient and the remainder behind it
wire [63:0] mul_product;
wire [31:0] mul_upper = op_size == 2'd0 ? {24'h0, mul_product[39:32]} :
                        op_size == 2'd1 ? {16'h0, mul_product[47:32]} :
                                                mul_product[63:32];
wire        mul_is_active_op = aluop == ALUJMP_IMUL3 || aluop == ALUJMP_IMUL4;
wire        dsp_done;
wire        dsp_active;
logic       dsp_completed;
wire        mul_start = exec && mul_is_active_op && !dsp_active &&
                        !dsp_completed && !dsp_done;

`ifdef P2I_CORE_FAST
// P2i Lab (fmul, the Fast core, 2026-12-05): the fast IMUL / MUL routines (decoder.sv instr_fmul,
// B10-B29). Their first word writes MDTMP (multmp) and TMPB (FMUL_LD, data_unit.sv); FMUL_GO
// starts the DSP once (no repeat loop, no done pulse: dsp_mul fast) and loads SIGMA with the low
// product: 8 / 16 bits from the combinational product, 32 bits from dsp_mul lo32.
// USTEP_IMUL_FLAGS, the next word, sets CF = OF from the full product (for 32 bits dsp_mul sum2:
// acc is written only at the end of that cycle); F6 / F7's (destination eAX_AL) also loads SIGMA
// with the high product, which their delay slot writes to eDX_AH. The products go through SIGMA,
// not result_r: a delay-slot register write is forwarded to the successor's address stage from
// SIGMA, OPR_R, COUNTR or all ones only (z486.sv dly_fwd_mux). data_unit.sv picks
// fmul_sigma_value and writes SIGMA (sg_fmul). The 386 routines read the same values as before:
// from the cycle after acc's write sum2 equals acc until the next 32-bit start.
// +p2i_fmul_stale (simulation, a broken version for the check): the registered product (acc, one
// product old in those two cycles for 32 bits) instead of lo32 / sum2.
logic fmul_stale_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fmul_stale")) fmul_stale_sim = 1'b1;
// synthesis translate_on
wire        fmul_go = exec && (aluop == ALUJMP_FMUL_GO);
wire [31:0] fmul_lo32;
wire [63:0] fmul_sum2;
wire [63:0] fmul_full = fmul_stale_sim ? mul_product : fmul_sum2;
wire [31:0] fmul_upper = (op_size == 2'd2) ? fmul_full[63:32] : mul_upper;
wire        fmul_lsign = (op_size == 2'd2) ? fmul_full[31] : mul_product[31];
wire [31:0] fmul_low = (op_size == 2'd0) ? {24'h0, mul_product[31:24]} :
                       (op_size == 2'd1) ? {16'h0, mul_product[31:16]} :
                       fmul_stale_sim ? mul_product[31:0] : fmul_lo32;
assign fmul_sigma_value = (aluop == ALUJMP_FMUL_GO) ? fmul_low : fmul_upper;
`endif

assign result = result_r;
// The DSP product puts the low half's sign bit at bit 31 for every size.
`ifdef P2I_CORE_FAST
assign imul_product_overflow =
    mul_overflow_by_size(fmul_upper, is_signed_mul && fmul_lsign, op_size);
`else
assign imul_product_overflow =
    mul_overflow_by_size(mul_upper, is_signed_mul && mul_product[31], op_size);
`endif
assign counter_early_exit = dsp_done && repeat_active && mul_is_active_op;
wire        dov_pre = (aluop == ALUJMP_PREDIV);                                 // P2i Lab (divov, divadd: below)
wire [31:0] dov_in  = {{16{op_size[1]}}, {8{op_size != 2'd0}}, 8'hFF};          // the operand's bits
wire        dov_z   = ((divtmp & dov_in) == 32'd0);
assign div_quotient_zero = dov_z;                                               // (divadd: one test for both)

dsp_mul dsp_multiplier (
    .clk(clk),
    .reset_n(reset_n),
`ifdef P2I_CORE_FAST
    .start(mul_start || fmul_go),
    .fast(fmul_go),
`else
    .start(mul_start),
`endif
    .op_size(op_size),
    .is_signed(is_signed_mul),
    .multiplicand(multmp),
    .multiplier(tmpb),
    .product(mul_product),
    .done(dsp_done),
`ifdef P2I_CORE_FAST
    .lo32(fmul_lo32),
    .sum2(fmul_sum2),
`endif
    .active(dsp_active)
);

always_ff @(posedge clk) begin
    if (!reset_n) begin
        dsp_completed       <= 1'b0;
        div_r_nonneg        <= 1'b1;
        idiv_dividend_neg   <= 1'b0;
        idiv_divisor_neg    <= 1'b0;
        div_first_cycle     <= 1'b0;
    end else begin
        if (instr_start)
            dsp_completed <= 1'b0;
        else if (dsp_done)
            dsp_completed <= 1'b1;

        if (exec) begin
            if (dest == DEST_MDTMP)
                multmp <= dest_value;
            if (dest == DEST_MDTMP4) begin
                divtmp               <= dest_value;
                div_r_nonneg          <= 1'b1;
                idiv_dividend_neg     <= 1'b0;
                idiv_divisor_neg      <= 1'b0;
                div_first_cycle       <= 1'b1;
            end

            case (aluop)
                ALUJMP_DIV7: begin
                    divtmp           <= d2_sel ? d2_q : div_iter_q_next;         // (div2)
                    div_r_nonneg      <= d2_sel ? d2_nn : div_iter_r_nonneg_next;
                    div_first_cycle  <= 1'b0;
                    div_flags_r      <= div_iter_flags_next;
                end
                ALUJMP_PREDIV: begin
                    divtmp               <= div_iter_q_next;
                    div_r_nonneg          <= div_iter_r_nonneg_next;
                    idiv_dividend_neg     <= div_dividend_neg;
                    idiv_divisor_neg      <= div_divisor_neg;
                    div_first_cycle       <= 1'b0;
                end
                ALUJMP_DIV5:
                    div_r_nonneg <= 1'b1;
                default: ;
            endcase

            if (aluop == ALUJMP_IMUL3 || aluop == ALUJMP_IMUL4)
                result_r <= op_size == 2'd0 ? {24'h0, mul_product[31:24]} :
                            op_size == 2'd1 ? {16'h0, mul_product[31:16]} :
                                                    mul_product[31:0];
            else if (aluop == ALUJMP_DIV7 || aluop == ALUJMP_PREDIV)
                result_r <= d2_sel ? d2_q : div_iter_q_next;                     // (div2)
            else if (dest == DEST_MDTMP4)
                result_r <= dest_value;
        end
    end
end

`ifdef P2I_CORE_FAST
// synthesis translate_off
// P2I FMUL MISMATCH (fmul): at every USTEP_IMUL_FLAGS (the fast routines' flag word and the 386
// routine's at 1B6), a reference multiply of the operands (MDTMP's multmp, TMPB) at the operand
// size and signedness against the low product the word writes (SIGMA in a fast routine, the
// word right after FMUL_GO; result_r at 1B6), the high product (fmul_upper: F6 / F7's eDX_AH,
// through SIGMA) and CF = OF (imul_product_overflow). Coverage at the end.
function automatic logic [63:0] fmul_ref_ext(input logic [31:0] v, input logic s,
                                             input logic [1:0] size);
    case (size)
        2'd0: fmul_ref_ext = {{56{s && v[7]}}, v[7:0]};
        2'd1: fmul_ref_ext = {{48{s && v[15]}}, v[15:0]};
        default: fmul_ref_ext = {{32{s && v[31]}}, v};
    endcase
endfunction
wire [63:0] fmul_ref = fmul_ref_ext(multmp, is_signed_mul, op_size) *
                       fmul_ref_ext(tmpb, is_signed_mul, op_size);
wire [31:0] fmul_ref_lo = (op_size == 2'd0) ? {24'h0, fmul_ref[7:0]} :
                          (op_size == 2'd1) ? {16'h0, fmul_ref[15:0]} : fmul_ref[31:0];
wire [31:0] fmul_ref_hi = (op_size == 2'd0) ? {24'h0, fmul_ref[15:8]} :
                          (op_size == 2'd1) ? {16'h0, fmul_ref[31:16]} : fmul_ref[63:32];
// CF = OF: the product does not fit the operand size (its low half sign- or zero-extended).
wire        fmul_ref_of = fmul_ref_ext(fmul_ref_lo, is_signed_mul, op_size) != fmul_ref;
int unsigned fmul_go8_n = 0, fmul_go16_n = 0, fmul_go32_n = 0, fmul_chk_n = 0;
logic        fmul_after_go = 1'b0;   // the last executed word was FMUL_GO
wire  [31:0] fmul_seen_lo = fmul_after_go ? sigma : result_r;
always @(posedge clk) begin
    if (!reset_n)
        fmul_after_go <= 1'b0;
    else if (exec)
        fmul_after_go <= (aluop == ALUJMP_FMUL_GO);
    if (reset_n && exec && (aluop == ALUJMP_FMUL_GO)) begin
        if (op_size == 2'd0)
            fmul_go8_n <= fmul_go8_n + 1;
        else if (op_size == 2'd1)
            fmul_go16_n <= fmul_go16_n + 1;
        else
            fmul_go32_n <= fmul_go32_n + 1;
    end
    if (reset_n && exec && (aluop == ALUJMP_USTEP_IMUL_FLAGS)) begin
        fmul_chk_n <= fmul_chk_n + 1;
        if ((fmul_seen_lo !== fmul_ref_lo) || (fmul_upper !== fmul_ref_hi) ||
            (imul_product_overflow !== fmul_ref_of))
            $fatal(1, "P2I FMUL MISMATCH: size %0d signed %0d operands %08x x %08x: low %08x high %08x of %0d, reference %08x %08x %0d (fast %0d)",
                   op_size, is_signed_mul, multmp, tmpb, fmul_seen_lo, fmul_upper,
                   imul_product_overflow, fmul_ref_lo, fmul_ref_hi, fmul_ref_of, fmul_after_go);
    end
end
final $display("[mul_div] fmul coverage: FMUL_GO 8 / 16 / 32 bits %0d %0d %0d, flag words checked %0d",
               fmul_go8_n, fmul_go16_n, fmul_go32_n, fmul_chk_n);
// synthesis translate_on
`else
// synthesis translate_off
// P2I FMUL (486 core): the fast routines' aluops never execute outside the Fast core (decoder.sv
// instr_fmul is 0 there, and nothing else enters B10-B29).
always @(posedge clk)
    if (reset_n && exec && ((aluop == ALUJMP_FMUL_LD) || (aluop == ALUJMP_FMUL_GO)))
        $fatal(1, "P2I FMUL: aluop %02x executes outside the Fast core", aluop);
// synthesis translate_on
`endif

// P2i Lab (divadd, space only, 2026-12-23): ONE ADDER FOR EACH NEGATION OF A DIVISION. Each stood here once for every operand size (8, 16
// and 32 bits, the dividend 16, 32 and 64), with a select behind the adders. The low bits of a negated double word are the negated low bits:
// one adder and the size's mask behind it are enough. The upper half of a negated dividend is ~SIGMA, plus 1 when the lower half is 0
// (dov_z); IDIV1 (SIGMA negated) and IDIV2 (the quotient with its sign) are other words of the microcode and use the same adder. The
// step of the division (div7_calc) adds and subtracts in one unit, and its carry or borrow is told by the sum's bit above the operand.
// Check "P2I DIVADD" (simulation) in every clock with a word that uses them, against the former form (p2i_dvr below; div7_ref).
// +p2i_divadd_break=N (simulation only, broken versions for it): 1, the upper half's 1 is always added; 2, a borrow is told like a carry
// of an addition without the operand's bit; 3, a quotient's sign is not looked at.
logic [1:0] divadd_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_divadd_break=%d", divadd_break_sim)) divadd_break_sim = 2'd0;
// synthesis translate_on
wire        dva_idiv2 = (aluop == ALUJMP_IDIV2);
wire [31:0] dva_x     = dva_idiv2 ? result_r : sigma;
wire        dva_inv   = dov_pre   ? div_dividend_neg :
                        dva_idiv2 ? ((idiv_dividend_neg ^ idiv_divisor_neg) && (divadd_break_sim != 2'd3)) : 1'b1;
wire        dva_ci    = dva_inv && (!dov_pre || dov_z || (divadd_break_sim == 2'd1));
wire [31:0] dva_u     = ((dva_x ^ {32{dva_inv}}) + {31'd0, dva_ci}) & dov_in;
assign div_dividend_neg   = div_sign_bit(sigma, op_size);
assign div_divisor_neg    = div_sign_bit(tmpb, op_size);
assign div_divisor_masked = tmpb & dov_in;
assign div_divisor_abs    = ((tmpb ^ {32{div_divisor_neg}}) + {31'd0, div_divisor_neg}) & dov_in;
assign prediv_q_in        = ((divtmp ^ {32{div_dividend_neg}}) + {31'd0, div_dividend_neg}) & dov_in;
assign prediv_r_in        = dva_u;
// synthesis translate_off
logic [31:0] p2i_dvr_abs, p2i_dvr_q, p2i_dvr_r, p2i_dvr_sv;
always_comb begin
    logic [15:0] full16;
    logic [31:0] full32;
    logic [63:0] full64;

    p2i_dvr_abs = div_sign_bit(tmpb, op_size) ?
        div_op_by_size(DIV_OP_NEGATE, tmpb, op_size) : div_op_by_size(DIV_OP_MASK, tmpb, op_size);
    p2i_dvr_q = div_op_by_size(DIV_OP_MASK, divtmp, op_size);
    p2i_dvr_r = div_op_by_size(DIV_OP_MASK, sigma, op_size);

    full16 = {sigma[7:0], divtmp[7:0]};
    full32 = {sigma[15:0], divtmp[15:0]};
    full64 = {sigma, divtmp};
    case (op_size)
        2'd0: begin
            if (div_dividend_neg)
                full16 = ~full16 + 16'h1;
            p2i_dvr_r = {24'h0, full16[15:8]};
            p2i_dvr_q = {24'h0, full16[7:0]};
        end
        2'd1: begin
            if (div_dividend_neg)
                full32 = ~full32 + 32'h1;
            p2i_dvr_r = {16'h0, full32[31:16]};
            p2i_dvr_q = {16'h0, full32[15:0]};
        end
        default: begin
            if (div_dividend_neg)
                full64 = ~full64 + 64'h1;
            p2i_dvr_r = full64[63:32];
            p2i_dvr_q = full64[31:0];
        end
    endcase
    p2i_dvr_sv = (aluop == ALUJMP_IDIV1) ? div_op_by_size(DIV_OP_NEGATE, sigma, op_size) :
                 (idiv_dividend_neg ^ idiv_divisor_neg) ? div_op_by_size(DIV_OP_NEGATE, result_r, op_size) :
                                                          div_op_by_size(DIV_OP_MASK, result_r, op_size);
end
// synthesis translate_on

always_comb begin
    logic        use_prediv;
    logic [31:0] q_in;
    logic [31:0] r_in;
    logic [31:0] d_in;
    logic        r_nonneg_in;

    use_prediv = aluop == ALUJMP_PREDIV;
    q_in = use_prediv ? prediv_q_in : divtmp;
    r_in = use_prediv ? prediv_r_in : sigma;
    d_in = use_prediv ? div_divisor_abs : div_divisor_masked;
    r_nonneg_in = use_prediv ? 1'b1 : div_r_nonneg;
    div7_calc(q_in, r_in, d_in, r_nonneg_in, op_size,
              div_iter_q_next, div_iter_r_next, div_iter_r_nonneg_next,
              div_iter_flags_next);
end
// synthesis translate_off
logic [31:0] p2i_d7_q, p2i_d7_r;
logic        p2i_d7_n;
logic [5:0]  p2i_d7_f;
longint      p2i_dva_n[4];
initial for (int k = 0; k < 4; k++) p2i_dva_n[k] = 0;
always_comb div7_ref(dov_pre ? p2i_dvr_q : divtmp, dov_pre ? p2i_dvr_r : sigma, dov_pre ? p2i_dvr_abs : div_op_by_size(DIV_OP_MASK, tmpb, op_size),
                     dov_pre ? 1'b1 : div_r_nonneg, op_size, p2i_d7_q, p2i_d7_r, p2i_d7_n, p2i_d7_f);
always @(posedge clk) if (reset_n && exec) begin
    if ((dov_pre || (aluop == ALUJMP_DIV7)) && ({div_iter_q_next, div_iter_r_next, div_iter_r_nonneg_next, div_iter_flags_next} !==
                                                {p2i_d7_q, p2i_d7_r, p2i_d7_n, p2i_d7_f}))
        $fatal(1, "P2I DIVADD MISMATCH: step %08x:%08x sign %b flags %06b, before %08x:%08x %b %06b (aluop %02x size %0d, %08x:%08x by %08x, sign %b)",
               div_iter_r_next, div_iter_q_next, div_iter_r_nonneg_next, div_iter_flags_next, p2i_d7_r, p2i_d7_q, p2i_d7_n, p2i_d7_f, aluop, op_size,
               sigma, divtmp, tmpb, div_r_nonneg);
    if (dov_pre && ({div_divisor_abs, prediv_q_in, prediv_r_in} !== {p2i_dvr_abs, p2i_dvr_q, p2i_dvr_r}))
        $fatal(1, "P2I DIVADD MISMATCH: operands %08x:%08x by %08x, before %08x:%08x by %08x (size %0d, %08x:%08x by %08x)", prediv_r_in, prediv_q_in,
               div_divisor_abs, p2i_dvr_r, p2i_dvr_q, p2i_dvr_abs, op_size, sigma, divtmp, tmpb);
    if (((aluop == ALUJMP_IDIV1) || dva_idiv2) && (sigma_value !== p2i_dvr_sv))
        $fatal(1, "P2I DIVADD MISMATCH: aluop %02x gives %08x, before %08x (size %0d, SIGMA %08x, quotient %08x)", aluop, sigma_value, p2i_dvr_sv,
               op_size, sigma, result_r);
    if (dov_pre) p2i_dva_n[0] <= p2i_dva_n[0] + 1;
    if (dov_pre && div_dividend_neg && dov_z) p2i_dva_n[1] <= p2i_dva_n[1] + 1;
    if (aluop == ALUJMP_DIV7) p2i_dva_n[2] <= p2i_dva_n[2] + 1;
    if ((aluop == ALUJMP_IDIV1) || dva_idiv2) p2i_dva_n[3] <= p2i_dva_n[3] + 1;
end
final $display("[mul_div] divadd coverage: signed divisions %0d, of them with a negative dividend whose low half is 0 %0d, steps %0d, signs put back %0d",
               p2i_dva_n[0], p2i_dva_n[1], p2i_dva_n[2], p2i_dva_n[3]);
// synthesis translate_on

// P2i Lab (div2, the Fast core, 2026-12-30): TWO QUOTIENT BITS A CLOCK. The division makes a bit a clock: 32 clocks for a double word, 2 to 3 % of the clocks of DOOM and
// of 3DBench. The remainder r is that of a division without restoring (-D <= r < D, its sign in div_r_nonneg): the next bit's is 2r + q -/+ D, and the one behind it
// 4r + qq -/+ 2D -/+ D, where only the second sign waits for the first step's result. So both of its values are made at once, with 3D and with D, and the first step's own
// sum only chooses. The three sums begin at registers and stand beside each other; everything is told modulo two times the operand's range, where the sign of r falls out.
// 3D is ready behind the first step (dv3_ok_r), and the last step is always a single one: its flags are DIV's (div_flags). COUNTR counts the bits: a double step
// goes when it is even and not 0, so a double word takes 17 clocks, a word 9, a byte 5. Check "P2I DIV2" (simulation): each double step against two of the former ones, and
// the number of bits of each division. +p2i_div2_off: as before. +p2i_div2_break=1 (the other sum), 2 (COUNTR counts one bit).
`ifdef P2I_CORE_FAST
logic        div2_off_sim = 1'b0;
logic [1:0]  div2_break_sim = 2'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_div2_off")) div2_off_sim = 1'b1;
    if ($value$plusargs("p2i_div2_break=%d", div2_break_sim)) $display("[mul_div] div2 broken on purpose: %0d", div2_break_sim);
end
// synthesis translate_on
logic [32:0] dv3_r;                                 // 3D
logic        dv3_ok_r = 1'b0;                       // the word that ran last is a step of this division: 3D stands
wire  [32:0] d2_d  = {1'b0, div_divisor_masked};
wire  [1:0]  d2_qb = (op_size == 2'd0) ? divtmp[7:6] : (op_size == 2'd1) ? divtmp[15:14] : divtmp[31:30];
wire  [33:0] d2_sa = {sigma, d2_qb[1], 1'b1}    + {d2_d  ^ {33{div_r_nonneg}}, div_r_nonneg};
wire  [33:0] d2_sx = {sigma[30:0], d2_qb, 1'b1} + {dv3_r ^ {33{div_r_nonneg}}, div_r_nonneg};
wire  [33:0] d2_sy = {sigma[30:0], d2_qb, 1'b1} + {d2_d  ^ {33{div_r_nonneg}}, div_r_nonneg};
wire         d2_n1 = !((op_size == 2'd0) ? d2_sa[9] : (op_size == 2'd1) ? d2_sa[17] : d2_sa[33]);
wire         d2_far = (d2_n1 == div_r_nonneg) ^ (div2_break_sim == 2'd1);                       // the second step goes the same way as the first: 3D
wire  [32:0] d2_v  = d2_far ? d2_sx[33:1] : d2_sy[33:1];
assign       d2_nn = !((op_size == 2'd0) ? d2_v[8] : (op_size == 2'd1) ? d2_v[16] : d2_v[32]);
assign       d2_r  = d2_v[31:0] & dov_in;
assign       d2_q  = {divtmp[29:0], d2_n1, d2_nn} & dov_in;
assign       d2_sel = dv3_ok_r && !cnt[0] && (cnt[4:1] != 4'd0) && !div2_off_sim;
assign       div_dbl = d2_sel && (div2_break_sim != 2'd2);
always_ff @(posedge clk) begin
    dv3_r <= d2_d + {d2_d[31:0], 1'b0};
    if (!reset_n)  dv3_ok_r <= 1'b0;
    else if (exec) dv3_ok_r <= (aluop == ALUJMP_DIV7);
end
// synthesis translate_off
logic [31:0] p2i_d2_q1, p2i_d2_r1, p2i_d2_q2, p2i_d2_r2;
logic        p2i_d2_n1, p2i_d2_n2;
logic [5:0]  p2i_d2_f1, p2i_d2_f2;
int          p2i_d2_bits = 0;
longint      p2i_d2_n[4];
initial for (int k = 0; k < 4; k++) p2i_d2_n[k] = 0;
always_comb begin
    div7_ref(divtmp, sigma, div_op_by_size(DIV_OP_MASK, tmpb, op_size), div_r_nonneg, op_size, p2i_d2_q1, p2i_d2_r1, p2i_d2_n1, p2i_d2_f1);
    div7_ref(p2i_d2_q1, p2i_d2_r1, div_op_by_size(DIV_OP_MASK, tmpb, op_size), p2i_d2_n1, op_size, p2i_d2_q2, p2i_d2_r2, p2i_d2_n2, p2i_d2_f2);
end
always @(posedge clk) if (reset_n && exec) begin
    if ((aluop == ALUJMP_DIV7) && d2_sel && ({d2_q, d2_r, d2_nn} !== {p2i_d2_q2, p2i_d2_r2, p2i_d2_n2}))
        $fatal(1, "P2I DIV2 MISMATCH: two bits give %08x:%08x sign %b, two single steps %08x:%08x %b (size %0d, %08x:%08x by %08x, sign %b)", d2_r, d2_q, d2_nn,
               p2i_d2_r2, p2i_d2_q2, p2i_d2_n2, op_size, sigma, divtmp, tmpb, div_r_nonneg);
    if (dest == DEST_MDTMP4)          p2i_d2_bits <= 0;
    else if (dov_pre)                 p2i_d2_bits <= p2i_d2_bits + 1;
    else if (aluop == ALUJMP_DIV7)    p2i_d2_bits <= p2i_d2_bits + (d2_sel ? 2 : 1);
    if ((aluop == ALUJMP_DIV5) && (p2i_d2_bits != ((op_size == 2'd0) ? 8 : (op_size == 2'd1) ? 16 : 32)))
        $fatal(1, "P2I DIV2 MISMATCH: a division of size %0d has made %0d bits", op_size, p2i_d2_bits);
    if ((aluop == ALUJMP_DIV7) && d2_sel) p2i_d2_n[op_size] <= p2i_d2_n[op_size] + 1;
    if ((aluop == ALUJMP_DIV7) && !d2_sel) p2i_d2_n[3] <= p2i_d2_n[3] + 1;
end
final $display("[mul_div] div2 coverage: steps of two bits %0d in bytes, %0d in words, %0d in double words, single ones %0d", p2i_d2_n[0], p2i_d2_n[1], p2i_d2_n[2], p2i_d2_n[3]);
// synthesis translate_on
`else
assign       d2_sel = 1'b0;
assign       d2_nn  = 1'b1;
assign       d2_q   = 32'd0;
assign       d2_r   = 32'd0;
`endif

// P2i Lab (divov, timing only, 2026-12-17): the overflow of a division: the dividend's high part is not below the divisor. For a signed
// one both were negated first, then compared: two or three additions one behind the other in front of the microcode's next
// address. One addition does it: high + not(divisor) + 1 carries when high >= divisor; a negative divisor is its own negation's
// negation, so high + divisor carries in its place. The high part of a negated dividend is not(high), plus 1 when the low part
// is 0: that 1 matters only when the sum is just below the carry, all ones (dov_m1, told without a carry: each bit's two
// operands against the two below). Bits above the operand are 0 and 1, which let the carry through. A divisor of 0 always carries.
// Check "P2I DIVOV". +p2i_divov_break=N (simulation only, broken versions for it): 1, that 1 is left out; 2, the divisor's sign is not
// looked at; 3, the largest negative quotient is refused.
logic [1:0] divov_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_divov_break=%d", divov_break_sim)) divov_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire dov_dn = dov_pre && div_sign_bit(sigma, op_size);
`Z486_KEEP_NODE wire dov_vn = dov_pre && div_sign_bit(tmpb, op_size) && (divov_break_sim != 2'd2);
wire [31:0] dov_x   = (sigma ^ {32{dov_dn}}) & dov_in;
wire [31:0] dov_y   = (tmpb ^ {32{!dov_vn}}) | ~dov_in;
wire [33:0] dov_sum = {1'b0, dov_x, 1'b1} + {1'b0, dov_y, !dov_vn};
wire        dov_m1  = &(dov_x ^ dov_y ^ {dov_x[30:0] & dov_y[30:0], !dov_vn}) && (divov_break_sim != 2'd1);
wire        dov_big = div_sign_bit(result_r, op_size) &&                   // IDIV2: the quotient's size, its sign known
                      (!(idiv_dividend_neg ^ idiv_divisor_neg) || ((result_r & {1'b0, dov_in[31:1]}) != 32'd0) || (divov_break_sim == 2'd3));
assign div_overflow_ns = (div_first_cycle && ((aluop == ALUJMP_DIV7) || dov_pre) && (dov_sum[33] || (dov_dn && dov_z && dov_m1))) ||
                         ((aluop == ALUJMP_IDIV2) && dov_big);
assign div_overflow = exec && div_overflow_ns;                    // (seqtgt)
// synthesis translate_off
logic   p2i_dov_ref;
longint p2i_dov_n = 0, p2i_dov_y_n = 0, p2i_dov_m_n = 0;
always @(posedge clk) begin
    if (reset_n && (div_overflow !== p2i_dov_ref))
        $fatal(1, "P2I DIVOV MISMATCH: overflow %b, by the compares %b (aluop %02x size %0d, %08x:%08x by %08x, quotient %08x)", div_overflow,
               p2i_dov_ref, aluop, op_size, sigma, divtmp, tmpb, result_r);
    if (reset_n && exec && div_first_cycle && ((aluop == ALUJMP_DIV7) || dov_pre)) begin
        p2i_dov_n <= p2i_dov_n + 1;
        if (div_overflow) p2i_dov_y_n <= p2i_dov_y_n + 1;
        if (dov_dn && dov_z && dov_m1 && !dov_sum[33]) p2i_dov_m_n <= p2i_dov_m_n + 1;
    end
end
final $display("[mul_div] divov coverage: divisions tested %0d, overflows %0d, by the low part's 1 alone %0d", p2i_dov_n, p2i_dov_y_n, p2i_dov_m_n);
always_comb begin
    logic [31:0] quotient;
    logic [31:0] signed_max;
    logic        signs_differ;

    quotient = div_op_by_size(DIV_OP_MASK, result_r, op_size);
    signed_max = op_size == 2'd0 ? 32'h0000_0080 :
                 op_size == 2'd1 ? 32'h0000_8000 : 32'h8000_0000;
    signs_differ = idiv_dividend_neg ^ idiv_divisor_neg;
    p2i_dov_ref = exec && (
        (div_first_cycle &&
         ((aluop == ALUJMP_DIV7 &&
           (div_divisor_masked == 32'd0 ||
            div_op_by_size(DIV_OP_MASK, sigma, op_size) >= div_divisor_masked)) ||
          (aluop == ALUJMP_PREDIV &&
           (div_divisor_abs == 32'd0 || prediv_r_in >= div_divisor_abs)))) ||
        (aluop == ALUJMP_IDIV2 &&
         (signs_differ ? quotient > signed_max : quotient >= signed_max)));
end
// synthesis translate_on

always_comb begin
    sigma_write = exec;
    sigma_value = sigma;
    case (aluop)
        ALUJMP_IMUL3,
        ALUJMP_IMUL4: sigma_value = mul_upper;
        ALUJMP_SZ_EX2: sigma_value = 32'd0;
        ALUJMP_DIV5: begin
            sigma_write = !div_r_nonneg;
            sigma_value = div_op_by_size(
                DIV_OP_MASK, sigma + div_divisor_masked, op_size);
        end
        ALUJMP_PREDIV: sigma_value = div_iter_r_next;
        ALUJMP_DIV7: sigma_value = d2_sel ? d2_r : div_iter_r_next;              // (div2)
        ALUJMP_IDIV1: begin
            sigma_write = idiv_dividend_neg;
            sigma_value = dva_u;                                                 // P2i Lab (divadd)
        end
        ALUJMP_IDIV2: sigma_value = dva_u;
        default: sigma_write = 1'b0;
    endcase
end

assign tmpb_write = exec && aluop == ALUJMP_PREDIV;
assign tmpb_value = div_divisor_abs;

always_comb begin
    logic        target_sign;
    logic [31:0] upper;

    target_sign = op_size == 2'd0 ? sigma[7] :
                  op_size == 2'd1 ? sigma[15] : sigma[31];
    upper = tmpd;
    if (aluop == ALUJMP_SZ_EX2) begin
        if (!is_signed_mul)
            target_sign = 1'b0;
    end else begin
        target_sign = is_signed_mul && target_sign;
        case (op_size)
            2'd0: upper = {24'h0, sigma[15:8]};
            2'd1: upper = {16'h0, sigma[31:16]};
            default: upper = tmpd;
        endcase
    end
    mul_flag_overflow = mul_overflow_by_size(upper, target_sign, op_size);
end

function automatic logic div_sign_bit(input [31:0] value, input [1:0] size);
    case (size)
        2'd0: div_sign_bit = value[7];
        2'd1: div_sign_bit = value[15];
        default: div_sign_bit = value[31];
    endcase
endfunction

function automatic logic [31:0] div_op_by_size(
    input logic op,
    input logic [31:0] value,
    input logic [1:0] size
);
    case (size)
        2'd0: div_op_by_size = op == DIV_OP_NEGATE ?
            {24'h0, (~value[7:0]) + 8'h1} : {24'h0, value[7:0]};
        2'd1: div_op_by_size = op == DIV_OP_NEGATE ?
            {16'h0, (~value[15:0]) + 16'h1} : {16'h0, value[15:0]};
        default: div_op_by_size = op == DIV_OP_NEGATE ?
            (~value) + 32'h1 : value;
    endcase
endfunction

function automatic logic mul_overflow_by_size(
    input [31:0] upper,
    input logic sign,
    input [1:0] size
);
    case (size)
        2'd0: mul_overflow_by_size = upper[7:0] != {8{sign}};
        2'd1: mul_overflow_by_size = upper[15:0] != {16{sign}};
        default: mul_overflow_by_size = upper != {32{sign}};
    endcase
endfunction

task automatic div7_calc(
    input  logic [31:0] q_in,
    input  logic [31:0] r_in,
    input  logic [31:0] d_in,
    input  logic        r_nonneg_prev_in,
    input  logic [1:0]  size,
    output logic [31:0] q_out,
    output logic [31:0] r_out,
    output logic        r_nonneg_out,
    output logic [5:0]  flags_out
);
    int unsigned width;
    logic [31:0] q;
    logic [31:0] r;
    logic [31:0] d;
    logic [34:0] width_mask;
    logic [34:0] r_extended;
    logic [33:0] r_shifted;
    logic [34:0] r_alu_a;
    logic [34:0] r_next_full;
    logic [31:0] q_next;
    logic [34:0] sign_mask;
    logic        step_low;

    case (size)
        2'd0: width = 8;
        2'd1: width = 16;
        default: width = 32;
    endcase
    q = div_op_by_size(DIV_OP_MASK, q_in, size);
    r = div_op_by_size(DIV_OP_MASK, r_in, size);
    d = div_op_by_size(DIV_OP_MASK, d_in, size);
    width_mask = (35'd1 << width) - 35'd1;
    r_extended = {3'b0, r} & width_mask;
    if (!r_nonneg_prev_in)
        r_extended = r_extended | (35'd1 << width);
    r_shifted = (r_extended << 1) | {{33{1'b0}}, q[width-1]};
    sign_mask = ~((35'd1 << (width + 2)) - 35'd1);
    r_alu_a = r_shifted[width+1] ?
        ({1'b0, r_shifted} | sign_mask) : {1'b0, r_shifted};
    // P2i Lab (divadd): one unit, the divisor inverted and 1 for a subtraction
    {r_next_full, step_low} = {r_alu_a, 1'b1} + {{3'b0, d} ^ {35{r_nonneg_prev_in}}, r_nonneg_prev_in};
    r_nonneg_out = ~r_next_full[width+2];
    q_next = q << 1;
    q_next[0] = r_nonneg_out;
    q_out = div_op_by_size(DIV_OP_MASK, q_next, size);
    r_out = div_op_by_size(DIV_OP_MASK, r_next_full[31:0], size);

    // The step's ALU flags at the operand width: the 386 leaves those of the
    // last step after DIV (SingleStepTests 386 captures), where a Cyrix part
    // leaves the flags unchanged.
    begin
        logic [31:0] a, res;
        logic        a_msb, b_msb, res_msb, carry;
        a   = r_shifted[31:0] & width_mask[31:0];
        res = r_next_full[31:0] & width_mask[31:0];
        a_msb   = a[width-1];
        b_msb   = d[width-1];
        res_msb = res[width-1];
        carry   = r_next_full[width] ^ (r_alu_a[width] && (divadd_break_sim != 2'd2));     // (divadd) the carry or the borrow into that bit
        flags_out[0] = carry;
        flags_out[1] = ~^res[7:0];
        flags_out[2] = a[4] ^ d[4] ^ res[4];
        flags_out[3] = res == 32'd0;
        flags_out[4] = res_msb;
        flags_out[5] = r_nonneg_prev_in ? ((a_msb ^ b_msb) & (a_msb ^ res_msb))
                                        : (~(a_msb ^ b_msb) & (a_msb ^ res_msb));
    end
endtask

// synthesis translate_off
// P2i Lab (divadd): the former step, for its check
task automatic div7_ref(
    input  logic [31:0] q_in,
    input  logic [31:0] r_in,
    input  logic [31:0] d_in,
    input  logic        r_nonneg_prev_in,
    input  logic [1:0]  size,
    output logic [31:0] q_out,
    output logic [31:0] r_out,
    output logic        r_nonneg_out,
    output logic [5:0]  flags_out
);
    int unsigned width;
    logic [31:0] q;
    logic [31:0] r;
    logic [31:0] d;
    logic [34:0] width_mask;
    logic [34:0] r_extended;
    logic [33:0] r_shifted;
    logic [34:0] r_alu_a;
    logic [34:0] r_next_full;
    logic [31:0] q_next;
    logic [34:0] sign_mask;

    case (size)
        2'd0: width = 8;
        2'd1: width = 16;
        default: width = 32;
    endcase
    q = div_op_by_size(DIV_OP_MASK, q_in, size);
    r = div_op_by_size(DIV_OP_MASK, r_in, size);
    d = div_op_by_size(DIV_OP_MASK, d_in, size);
    width_mask = (35'd1 << width) - 35'd1;
    r_extended = {3'b0, r} & width_mask;
    if (!r_nonneg_prev_in)
        r_extended = r_extended | (35'd1 << width);
    r_shifted = (r_extended << 1) | {{33{1'b0}}, q[width-1]};
    sign_mask = ~((35'd1 << (width + 2)) - 35'd1);
    r_alu_a = r_shifted[width+1] ?
        ({1'b0, r_shifted} | sign_mask) : {1'b0, r_shifted};
    r_next_full = r_nonneg_prev_in ?
        (r_alu_a - {3'b0, d}) : (r_alu_a + {3'b0, d});
    r_nonneg_out = ~r_next_full[width+2];
    q_next = q << 1;
    q_next[0] = r_nonneg_out;
    q_out = div_op_by_size(DIV_OP_MASK, q_next, size);
    r_out = div_op_by_size(DIV_OP_MASK, r_next_full[31:0], size);

    // The step's ALU flags at the operand width: the 386 leaves those of the
    // last step after DIV (SingleStepTests 386 captures), where a Cyrix part
    // leaves the flags unchanged.
    begin
        logic [31:0] a, res;
        logic        a_msb, b_msb, res_msb, carry;
        a   = r_shifted[31:0] & width_mask[31:0];
        res = r_next_full[31:0] & width_mask[31:0];
        a_msb   = a[width-1];
        b_msb   = d[width-1];
        res_msb = res[width-1];
        carry   = r_nonneg_prev_in ? (a < d) : ({1'b0, a} + {1'b0, d}) >> width != 0;
        flags_out[0] = carry;
        flags_out[1] = ~^res[7:0];
        flags_out[2] = a[4] ^ d[4] ^ res[4];
        flags_out[3] = res == 32'd0;
        flags_out[4] = res_msb;
        flags_out[5] = r_nonneg_prev_in ? ((a_msb ^ b_msb) & (a_msb ^ res_msb))
                                        : (~(a_msb ^ b_msb) & (a_msb ^ res_msb));
    end
endtask
// synthesis translate_on

endmodule
