// fpu_arith: arithmetic core of the x87 FPU (P2i Lab, option C), narrow datapath.
//
// 80-bit extended operands (sign, 15-bit exponent, 64-bit significand with an
// explicit integer bit). One operation at a time, computed in steps on a few
// shared units, each used at most once per cycle:
//   - one 68-bit adder (add, subtract, compare, rounding increment, negation,
//     division and square-root steps);
//   - one right shifter of 0 to 15 positions per cycle, with sticky bit
//     (alignment, subnormal results, integer conversion), and one left shifter
//     of 0 to 15 positions per cycle (normalization: 15 positions while the top
//     15 bits are zero, then a counted shift);
//   - one 64 x 16 multiplier (three 27 x 16 DSP products, pipelined) with an
//     80-bit accumulator; at Fast also one 27 x 27 DSP product for two
//     significands of at most 27 bits (R22);
//   - an 18-bit exponent unit.
// Working significands use a 68-bit frame: bit 67 carry, bits 66:3 the 64-bit
// significand, bits 2:0 guard bits (bit 2 the first bit below the significand,
// bits 1:0 sticky). The start cycle registers the operands and their classes;
// S_SETUP decides. Every floating-point result leaves through one packing stage
// (S_OUT) from the sign, exponent and significand registers.
//
// Operations (op):
//   add, sub       alignment, 68-bit add, normalization
//   mul            64 x 64 bits in 4 passes of 64 x 16 bits (fewer when the low 16-bit
//                  chunks of the multiplier are zero: m32 operands, short constants)
//   div, sqrt      one quotient / root bit per cycle (65 cycles), exact remainder
//   round to int   FRNDINT: integer rounding, then normalization (second pass)
//   to integer     FIST m16/m32/m64: rounded with RC, range checked
//   from integer   FILD: 64-bit two's complement integer, exact
//   from f32, f64  FLD m32/m64: exact
//   to f32, f64    FST m32/m64: rounded with RC to the single or double format
//   compare        FCOM (signaling) and FUCOM (quiet): less, equal, unordered
// Results are rounded exactly as Berkeley SoftFloat 3e does (roundPackToExtF80,
// roundPackToF32/F64, roundToI64, extF80_roundToInt): x87 precision control
// (24, 53 or 64 bits with the full exponent range), the 4 x87 rounding modes,
// tininess after rounding. Flags: IE (invalid), ZE (divide by zero), OE
// (overflow), UE (underflow), PE (inexact), DE (denormal operand, the x87's
// own flag), and C1 (the x87 status bit: the result was rounded up in
// magnitude).
//
// Special values follow SoftFloat's 8086 (x87) specialization: default NaN
// FFFF C000000000000000, NaN propagation of softfloat_propagateNaNExtF80UI,
// integer indefinite 8000h / 8000 0000h / 8000 0000 0000 0000h. Encodings with
// a clear integer bit and a non-zero exponent (unnormals, pseudo-infinities,
// pseudo-NaNs) are invalid operands, as on the 387 and the 486: IE and the
// default result. Pseudo-denormals (exponent 0, integer bit set) are denormals.
//
// Masked and unmasked overflow and underflow (om, um = the OM and UM bits of
// the control word): masked, the IEEE default results above, with UE only for
// a tiny and inexact result. Unmasked, UE is set for any tiny result, and an
// extended result of add, sub, mul, div or sqrt (a register destination) is
// rounded with an unbounded exponent, then stored with the exponent moved by
// 24576 (6000h) back into range, as on the 387 and the 486. For FST m32/m64 an
// unmasked OE or UE sets that flag alone (no PE, no C1): the instruction layer
// stores nothing.
//
// DE follows the real x87 (checked against an Intel Core i5-13400F with x87ref):
// a denormal operand sets DE, except when the operation is invalid (IE) or a
// division by zero (ZE).
//
// The inputs are read on the start cycle only. The flags are valid with done.

module fpu_arith (
    input             clk,
    input             rst_n,

    input             start,
    input             abort,       // P2i Lab (sp24, the Fast core): in the cycle after a start: drop this operation (fpu_sp24,
                                   // at the end of this file, gives its result)
    input      [4:0]  op,          // OP_* below
    input      [79:0] a,           // first operand (FILD: a[63:0], FLD m32: a[31:0], FLD m64: a[63:0])
    input      [79:0] b,           // second operand
    input      [1:0]  rc,          // x87 RC: 0 nearest even, 1 down, 2 up, 3 toward zero
    input      [1:0]  pc,          // x87 PC: 0 single (24 bits), 2 double (53), 3 extended (64), 1 reserved
    input             om,          // overflow masked (control word OM)
    input             um,          // underflow masked (control word UM)
    input             keep_snan,   // FLD m32/m64 conversion of an arithmetic operand: a signaling
                                   // NaN stays signaling and raises nothing here (the arithmetic does)
    input             de_in,       // an operand was a denormal in its memory format (m32 / m64):
                                   // DE as for a denormal register operand
    input             fast,        // P2i Lab (R22-R24): the Fast setting (fpu_core: t_rate 0), read on
                                   // the start cycle; 0 (the 486 settings) keeps every cycle as before
    input      [1:0]  kz_a,        // P2i Lab (ksel, the Fast core): the start of a multiplication: the zero
    input      [1:0]  kz_b,        // 16-bit chunks at the low end of a's and b's significands, at most 3
    input      [63:0] fm,          // P2i Lab (x87pre): the memory operand of FROMF64; FROMF32's in its upper half
    input             fm_f32,      // ...which of the two

    output reg        busy,
    output reg        done,        // one-cycle pulse: z and the flags are valid
    output reg [79:0] z,           // result (FIST m16/m32/m64: z[63:0] sign-extended; FST m32: z[31:0];
                                   // FST m64: z[63:0]; compare: z[2:0] = { unordered, equal, less })
    output reg        f_ie,
    output reg        f_ze,
    output reg        f_oe,
    output reg        f_ue,
    output reg        f_pe,
    output reg        f_de,
    output reg        f_c1,
    output reg [4:0]  f_q,         // FPREM, FPREM1: { quotient valid (not a NaN, invalid, unsupported
                                   // operand), C2 (partial remainder), Q2, Q1, Q0 }
    output reg [15:0] zexp,        // FXTRACT: the true exponent of the operand (signed)
    // R20 (P2i Lab): a rounded result in range is ready in S_RND2 itself: early = 1 in that
    // cycle, with z_n and fl_n = { IE ZE OE UE PE DE C1 }, what z and the flags hold from the
    // next cycle on, where done still pulses (fpu_core takes the early result and skips that done)
    output            early,
    output     [79:0] z_n,
    output     [6:0]  fl_n,
    // P2i Lab (umx3, the Fast core): from the cycle after S_SETUP of an add, subtract, multiply or
    // divide that can give no exception but PE, to the next start (see p3ok below); 0 at the 486
    // core
    output            p3ok,
    // P2i Lab (umx12): the value p3ok takes at the end of a start cycle, in that cycle
    output            p3ok_now
);

localparam [4:0] OP_ADD    = 5'd0;
localparam [4:0] OP_SUB    = 5'd1;
localparam [4:0] OP_MUL    = 5'd2;
localparam [4:0] OP_DIV    = 5'd3;
localparam [4:0] OP_SQRT   = 5'd4;
localparam [4:0] OP_RNDINT = 5'd5;
localparam [4:0] OP_TOI16  = 5'd6;
localparam [4:0] OP_TOI32  = 5'd7;
localparam [4:0] OP_TOI64  = 5'd8;
localparam [4:0] OP_FROMI  = 5'd9;
localparam [4:0] OP_FROMF32 = 5'd10;
localparam [4:0] OP_FROMF64 = 5'd11;
localparam [4:0] OP_TOF32  = 5'd12;
localparam [4:0] OP_TOF64  = 5'd13;
localparam [4:0] OP_CMP    = 5'd14;
localparam [4:0] OP_UCMP   = 5'd15;
localparam [4:0] OP_SCALE  = 5'd16;   // FSCALE: a x 2^trunc(b), rounded to 64 bits
localparam [4:0] OP_PREM   = 5'd17;   // FPREM: a - b x chop(a / b), partial for D >= 64
localparam [4:0] OP_PREM1  = 5'd18;   // FPREM1: a - b x nearest(a / b), partial for D >= 64
localparam [4:0] OP_XTRACT = 5'd19;   // FXTRACT: the significand of a (exponent 3FFFh), zexp
localparam [4:0] OP_TRED   = 5'd20;   // a reduced by the 486's 66-bit pi/2: FPREM1 by 4 x 0.C90FDAA2 2168C234 C / 2

localparam [63:0] SIG_ONE  = 64'h8000000000000000;    // integer bit: infinity, powers of two
localparam [63:0] SIG_QNAN = 64'hC000000000000000;    // default NaN; quiet bit of a NaN

// format of the result
localparam [1:0] FMT_EXT = 2'd0;
localparam [1:0] FMT_F32 = 2'd1;
localparam [1:0] FMT_F64 = 2'd2;

localparam [4:0] S_IDLE     = 5'd0;
localparam [4:0] S_ALIGN    = 5'd1;    // add/sub: shift the operand with the smaller exponent (Y) right
localparam [4:0] S_ADD      = 5'd2;
localparam [4:0] S_NORM     = 5'd3;    // normalize X (carry, zero, left shifts), then round or pack
localparam [4:0] S_NORMA    = 5'd4;    // mul/div/sqrt: normalize the first operand (X)
localparam [4:0] S_NORMB    = 5'd5;    // mul/div: normalize the second operand (Y)
localparam [4:0] S_MUL      = 5'd6;
localparam [4:0] S_MUL_END  = 5'd7;
localparam [4:0] S_DIVSET   = 5'd8;
localparam [4:0] S_DIV      = 5'd9;
localparam [4:0] S_DIV_END  = 5'd10;
localparam [4:0] S_SQRTSET  = 5'd11;
localparam [4:0] S_SQRT     = 5'd12;
localparam [4:0] S_SQRT_END = 5'd13;
localparam [4:0] S_DEN      = 5'd14;   // shift X right by r_dist (subnormal result, integer conversion)
localparam [4:0] S_RND1     = 5'd15;   // rounding increment
localparam [4:0] S_RND2     = 5'd16;   // rounding decisions
localparam [4:0] S_NEG      = 5'd17;   // FILD: magnitude of a negative integer
localparam [4:0] S_TOINT    = 5'd18;   // FIST: range check and sign
localparam [4:0] S_TOINT2   = 5'd19;   // FIST: result
localparam [4:0] S_ADDNEG   = 5'd20;   // add/sub: magnitude of a negative difference
localparam [4:0] S_CMP      = 5'd21;   // FCOM/FUCOM: result
localparam [4:0] S_NAN      = 5'd22;   // two NaNs of the same kind: the larger significand
localparam [4:0] S_OUT      = 5'd23;   // pack sign, exponent and significand into z
localparam [4:0] S_SETUP    = 5'd24;   // decisions on the registered operands
localparam [4:0] S_PREMSET  = 5'd25;   // FPREM, FPREM1: quotient bits to compute
localparam [4:0] S_PREM_END = 5'd26;   // the remainder of the chopped quotient
localparam [4:0] S_PREM1RND = 5'd27;   // FPREM1: 2 x remainder against the modulus
localparam [4:0] S_PREM1SUB = 5'd28;   // FPREM1: quotient rounded up, modulus - remainder
localparam [4:0] S_M27      = 5'd29;   // R22: the 27 x 27 product normalized into X

//------------------------------------------------------------------------------ helpers

// leading zeros of a 15-bit value (15 when zero)
function [3:0] lzc15;
    input [14:0] v;
    integer i;
    reg found;
    begin
        lzc15 = 4'd15;
        found = 1'b0;
        for (i = 14; i >= 0; i = i - 1)
            if (!found && v[i]) begin
                lzc15 = 4'd14 - i[3:0];
                found = 1'b1;
            end
    end
endfunction

// shift distance limited to 68 (68 or more: every bit goes into the sticky bit)
function [17:0] clamp68;
    input signed [17:0] d;
    begin
        clamp68 = (d >= 18'sd68) ? 18'd68 : d[17:0];
    end
endfunction

// first step of a right shift: at most 15 positions
function [3:0] min15;
    input [17:0] d;
    begin
        min15 = (d >= 18'd15) ? 4'd15 : d[3:0];
    end
endfunction

// integer indefinite of FIST
function [63:0] int_indef;
    input [4:0] o;
    begin
        int_indef = (o == OP_TOI16) ? 64'h0000000000008000 :
                    (o == OP_TOI32) ? 64'h0000000080000000 : 64'h8000000000000000;
    end
endfunction

// a value in its format
function [79:0] pack;
    input [1:0]  fmt;
    input        s;
    input [14:0] e;
    input [63:0] m;
    begin
        pack = (fmt == FMT_F32) ? { 48'd0, s, e[7:0], m[62:40] } :
               (fmt == FMT_F64) ? { 16'd0, s, e[10:0], m[62:11] } : { s, e, m };
    end
endfunction

//------------------------------------------------------------------------------ state

reg [79:0] z_old;                 // P2i Lab (npk): the result as it was kept before, for the checks
reg [4:0]  state;
reg [6:0]  count;
reg [4:0]  r_op;
reg [5:0]  r_steps;               // FPREM: quotient bits - 1
reg signed [17:0] r_eb2;          // FPREM: exponent of the normalized modulus
reg        r_c2;                  // FPREM: partial remainder
reg        r_qv;                  // FPREM: the quotient bits are meaningful
reg [1:0]  r_rc;
reg [1:0]  r_pc;
reg [1:0]  r_fmt;
reg        r_om, r_um;
reg        r_keep;                // keep_snan
reg        r_dein;                // de_in
reg        r_fast;                // fast (R22-R24)
reg        r_sign;                // sign of the result (first operand's sign before a compare)
reg        r_sb;                  // second operand's sign
reg        r_sub;                 // add/sub: magnitude subtraction
reg [14:0] r_ea, r_eb;            // exponent fields of the operands
reg signed [17:0] r_exp;          // exponent of the value in X (bias 3FFFh, or rebased for f32/f64)
reg [17:0] r_dist;                // remaining right shift (S_ALIGN, S_DEN)
reg [3:0]  amt_r;                 // right shift of the current step: min(r_dist, 15)
reg [67:0] X;                     // working significand (68-bit frame)
reg [67:0] Y;                     // second significand: smaller operand, multiplier, divisor
reg [67:0] R;                     // div/sqrt remainder; rounded value after S_RND1
reg [64:0] Q;                     // quotient / root bits
reg [79:0] acc;                   // multiplication accumulator (product bits 127:48 at the end)
reg [63:0] mul_a;                 // multiplicand, loaded on entering S_MUL (DSP input registers)
reg [15:0] chunk_r;               // 16 multiplier bits for the DSP products (the first chunk is
                                  // loaded on entering S_MUL)
reg [42:0] p0_r, p1_r;            // significand bits 26:0 and 53:27 x chunk_r
reg [25:0] p2_r;                  // significand bits 63:54 x chunk_r
reg        mul_v;                 // p0_r..p2_r hold the products of a chunk (S_MUL after its first cycle)
reg        mul_stk;               // OR of the product bits shifted out of the accumulator
reg [53:0] p27_r;                 // R22: X[66:40] x Y[66:40], registered every cycle at Fast
reg        norm_y;                // the left shifter works on Y (S_NORMB)
reg [3:0]  lz_r;                  // counted left shift (leading zeros of bits 66:52)
reg        lz_ok;                 // lz_r is valid for the current X or Y
reg        r_ie, r_ze, r_de;
reg        r_pe1, r_c1;           // inexact and rounded up of a first rounding (FRNDINT, FIST)
reg        r_pass2;               // FRNDINT: second pass (normalization of the integer)
reg        r_tiny;                // the rounding found a tiny result
reg        r_den;                 // second rounding of a tiny result, after its denormalization
reg        r_rnz, r_tie, r_c1r;   // last rounding increment: inexact, tie, rounded up
reg        r_in2;                 // R20: the state is S_RND2
reg        r_ea0, r_ea1;          // R20: S_RND2's result is early, without / with a rounding carry
reg [14:0] r_expp;                // R20: r_exp + 1, the exponent after a rounding carry
reg        r_ovf;                 // FIST: invalid (integer indefinite)
reg        r_cun, r_bz, r_egt, r_eeq, r_cie, r_cde;   // compare: unordered, both zero, exponents, IE, DE
reg        r_cge, r_caz;          // significand compare in S_SETUP: first >= second, equal
// classes of the operands, registered on the start cycle
// P2i Lab (xcls, timing only, 2026-12-17): registered with the operands: is the exponent all ones, is it 0, are the significand's
// bits 31:0 and 61:32 zero, its bits 62 and 63. The classes are one gate behind these. They were registered themselves, at the end of
// the operand's own way. Check "P2I XCLS". +p2i_xcls_break=N (simulation only, broken versions for it): 1, bits 61:32 count as
// zero; 2, FPTAN's and FSIN's modulus has the class of the other operand; 3, a denormal second operand is not told.
reg        ca_emax, ca_ezero, ca_z0, ca_z1, ca_m62, ca_m63;
reg        cb_emax, cb_ezero, cb_z0, cb_z1, cb_m62, cb_m63;
reg  [1:0] xcls_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_xcls_break=%d", xcls_break_sim)) xcls_break_sim = 2'd0;
// synthesis translate_on
wire       ca_nan   = ca_emax && !(ca_z0 && ca_z1 && !ca_m62);
wire       ca_inf   = ca_emax && ca_z0 && ca_z1 && !ca_m62;
wire       ca_snan  = ca_emax && !(ca_z0 && ca_z1) && !ca_m62;
wire       ca_zero  = !ca_emax && ca_z0 && ca_z1 && !ca_m62 && !ca_m63;
wire       ca_den   = ca_ezero && !(ca_z0 && ca_z1 && !ca_m62 && !ca_m63);
wire       ca_unsup = !ca_ezero && !ca_m63;          // unnormal, pseudo-infinity, pseudo-NaN
wire       cb_nan   = cb_emax && !(cb_z0 && cb_z1 && !cb_m62);
wire       cb_inf   = cb_emax && cb_z0 && cb_z1 && !cb_m62;
wire       cb_snan  = cb_emax && !(cb_z0 && cb_z1) && !cb_m62;
wire       cb_zero  = !cb_emax && cb_z0 && cb_z1 && !cb_m62 && !cb_m63;
wire       cb_den   = cb_ezero && !(cb_z0 && cb_z1 && !cb_m62 && !cb_m63);
wire       cb_unsup = !cb_ezero && !cb_m63;
reg        cf_emax, cf_ezero, cf_fzero, cf_fsnan;     // FLD m32/m64 operand

//------------------------------------------------------------------------------ operands (start cycle)

wire        sa = a[79];
wire [14:0] ea = a[78:64];
wire [63:0] ma = a[63:0];
wire        sb = b[79];
wire [14:0] eb = b[78:64];
wire [63:0] mb = b[63:0];

// P2i Lab (x87pre): FLD m32 / m64's operand (its class, below). Check: the same from a, where it was looked at.
// +p2i_x87cf_break (simulation only, a broken version for it): an m32 operand is classed as an m64 one.
reg  x87cf_break_sim = 1'b0;
wire f32_c = fm_f32 && !x87cf_break_sim;
// synthesis translate_off
initial if ($test$plusargs("p2i_x87cf_break")) x87cf_break_sim = 1'b1;
reg [3:0] p2i_cf_ref;
always @(posedge clk) begin
    if (state == S_IDLE)
        p2i_cf_ref <= { (op == OP_FROMF32) ? (a[30:23] == 8'hFF) : (a[62:52] == 11'h7FF),
                        (op == OP_FROMF32) ? (a[30:23] == 8'd0)  : (a[62:52] == 11'd0),
                        (op == OP_FROMF32) ? (a[22:0] == 23'd0)  : (a[51:0] == 52'd0),
                        (op == OP_FROMF32) ? ((a[22:0] != 23'd0) && !a[22]) : ((a[51:0] != 52'd0) && !a[51]) };
    if (rst_n && (state == S_SETUP) && ((r_op == OP_FROMF32) || (r_op == OP_FROMF64)) && ({ cf_emax, cf_ezero, cf_fzero, cf_fsnan } !== p2i_cf_ref))
        $fatal(1, "P2I X87PRE MISMATCH (memory operand): class %b, was %b (op %0d)", { cf_emax, cf_ezero, cf_fzero, cf_fsnan }, p2i_cf_ref, r_op);
end
// synthesis translate_on

wire two_ops_in = (op == OP_ADD) || (op == OP_SUB) || (op == OP_MUL) || (op == OP_DIV) ||
                  (op == OP_CMP) || (op == OP_UCMP) || (op == OP_SCALE) || (op == OP_PREM) || (op == OP_PREM1);

//------------------------------------------------------------------------------ decisions (S_SETUP)

wire two_ops = (r_op == OP_ADD) || (r_op == OP_SUB) || (r_op == OP_MUL) || (r_op == OP_DIV) ||
               (r_op == OP_CMP) || (r_op == OP_UCMP) || (r_op == OP_SCALE) || (r_op == OP_PREM) ||
               (r_op == OP_PREM1);
wire op_prem = (r_op == OP_PREM) || (r_op == OP_PREM1) || (r_op == OP_TRED);
wire prem1   = (r_op == OP_PREM1) || (r_op == OP_TRED);     // the quotient rounded to nearest
// R5 (P2i Lab, simulation switches): +p2i_r5_off, a rounded result in range waits for S_OUT
// again (the rule before R5); +p2i_r5_break, a broken version for the checks (the exponent
// before the rounding carry is packed)
reg r5_off_sim = 1'b0;
reg r5_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_r5_off")) r5_off_sim = 1'b1;
    if ($test$plusargs("p2i_r5_break")) r5_break_sim = 1'b1;
end
// synthesis translate_on
// R16 (P2i Lab, simulation switches): +p2i_r16_off, the states as before R16 (S_ADD -> S_NORM,
// S_SETUP -> S_CMP, S_TOINT -> S_TOINT2); +p2i_r16_break=N, a broken version for the checks:
// 1 the carry out of S_ADD keeps the exponent, 2 the compare in S_SETUP inverts "less",
// 3 S_TOINT does not negate a negative integer
reg       r16_off_sim = 1'b0;
reg       prempd_off_sim = 1'b0;        // P2i Lab (prempd): +p2i_prempd_off (simulation): the pseudo-denormal stays one
reg [1:0] r16_break_sim = 2'd0;
// synthesis translate_off
integer r16_bv;
initial begin
    if ($test$plusargs("p2i_r16_off")) r16_off_sim = 1'b1;
    if ($test$plusargs("p2i_prempd_off")) prempd_off_sim = 1'b1;
    if ($value$plusargs("p2i_r16_break=%d", r16_bv)) r16_break_sim = r16_bv[1:0];
end
// synthesis translate_on
// R17 (P2i Lab, simulation switches): +p2i_r17_off, the shifts and packs as before R17 (right
// shifts of at most 15 positions per cycle, left shifts of 15 positions or a counted amount after
// a count cycle, S_NORM -> S_OUT); +p2i_r17_break=N, a broken version for the checks: 1 the pack
// of S_NORM for a normal X adds one to the exponent, 2 the same for the pack after a fine left
// shift, 3 a left shift of 32 positions takes 16 off the exponent, 4 a right shift drops the
// sticky bits of its 16-position steps, 5 an exact zero of S_NORM is packed positive
reg       r17_off_sim = 1'b0;
reg [2:0] r17_break_sim = 3'd0;
// synthesis translate_off
integer r17_bv;
initial begin
    if ($test$plusargs("p2i_r17_off")) r17_off_sim = 1'b1;
    if ($value$plusargs("p2i_r17_break=%d", r17_bv)) r17_break_sim = r17_bv[2:0];
end
// synthesis translate_on
// R18 (P2i Lab, simulation switches): +p2i_r18_off, the multiplication as before R18 (a cycle
// count 4 in S_MUL for the last chunk); +p2i_r18_break, a broken version for the checks
// (S_MUL_END leaves out the sticky bits of its own add)
reg r18_off_sim = 1'b0;
reg r18_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_r18_off")) r18_off_sim = 1'b1;
    if ($test$plusargs("p2i_r18_break")) r18_break_sim = 1'b1;
end
// synthesis translate_on
// R20 (P2i Lab, simulation switches): +p2i_r20_off, no early result (early stays 0, as before
// R20); +p2i_r20_break=N, a broken version for the checks: 1 z_n packs the exponent before the
// rounding carry, 2 fl_n without PE, 3 early also for a result that the carry takes out of range
reg       r20_off_sim = 1'b0;
reg [1:0] r20_break_sim = 2'd0;
// synthesis translate_off
integer r20_bv;
initial begin
    if ($test$plusargs("p2i_r20_off")) r20_off_sim = 1'b1;
    if ($value$plusargs("p2i_r20_break=%d", r20_bv)) r20_break_sim = r20_bv[1:0];
end
// synthesis translate_on
// M4 (area, P2i Lab, simulation switch): +p2i_m4_break, a broken version for the checks: the shared
// packer (pk, below) leaves out the shift of a value that S_NORM's left shift normalizes
reg m4_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_m4_break")) m4_break_sim = 1'b1;
// synthesis translate_on
// R11 (P2i Lab, simulation switches): +p2i_r11_off, 65 quotient / root bits at every precision (as
// before R11); +p2i_r11_break=N, a broken version for the checks: 1 a shortened division or root
// without the remainder in its sticky bit, 2 one bit fewer (the rounding bit lost), 3 a shortened
// root without the radicand bits not yet read in its sticky bit
reg       r11_off_sim = 1'b0;
reg [1:0] r11_break_sim = 2'd0;
// synthesis translate_off
integer r11_bv;
initial begin
    if ($test$plusargs("p2i_r11_off")) r11_off_sim = 1'b1;
    if ($value$plusargs("p2i_r11_break=%d", r11_bv)) r11_break_sim = r11_bv[1:0];
end
// synthesis translate_on
// R22 (P2i Lab, mul27, simulation switches): +p2i_mul27_off, every multiplication through S_MUL as
// before; +p2i_mul27_break, a broken version for the checks (S_M27 keeps the exponent of a product
// whose top bit is clear: those results twice too large)
reg m27_off_sim = 1'b0;
reg m27_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_mul27_off")) m27_off_sim = 1'b1;
    if ($test$plusargs("p2i_mul27_break")) m27_break_sim = 1'b1;
end
// synthesis translate_on
// R23 (P2i Lab, setsh, simulation switches): +p2i_setsh_off, the alignment of add / sub and FIST's
// right shift in S_ALIGN / S_DEN as before; +p2i_setsh_break=N, a broken version for the checks:
// 1 S_SETUP's shift drops its sticky bits, 2 FIST's shift one position too far
reg       sh_off_sim = 1'b0;
reg [1:0] sh_break_sim = 2'd0;
// synthesis translate_off
integer sh_bv;
initial begin
    if ($test$plusargs("p2i_setsh_off")) sh_off_sim = 1'b1;
    if ($value$plusargs("p2i_setsh_break=%d", sh_bv)) sh_break_sim = sh_bv[1:0];
end
// synthesis translate_on
// R24 (P2i Lab, toi1, simulation switches): +p2i_toi1_off, FIST's range check and sign in S_TOINT
// as before; +p2i_toi1_break, a broken version for the checks (S_RND2 does not negate a negative
// integer)
reg t1_off_sim = 1'b0;
reg t1_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_toi1_off")) t1_off_sim = 1'b1;
    if ($test$plusargs("p2i_toi1_break")) t1_break_sim = 1'b1;
end
// synthesis translate_on
// R25 (P2i Lab, rnd1m, simulation switches; Fast core only): +p2i_rnd1m_off, the rounding in S_RND1
// and S_RND2 as before; +p2i_rnd1m_break=N, a broken version for the checks: 1 a tie is not rounded
// to even, 2 the carry of the increment is lost, 3 PE is lost, 4 the range also takes an r_exp in
// [0, 1FFFh] (a tiny result then skips its denormalization; R25-BAND reports it)
`ifdef P2I_CORE_FAST
reg       rm_off_sim = 1'b0;
reg [2:0] rm_break_sim = 3'd0;
// synthesis translate_off
integer rm_bv;
initial begin
    if ($test$plusargs("p2i_rnd1m_off")) rm_off_sim = 1'b1;
    if ($value$plusargs("p2i_rnd1m_break=%d", rm_bv)) rm_break_sim = rm_bv[2:0];
end
// synthesis translate_on
`endif
// P2i Lab (optoi, timing only, 2026-12-17): whether the operation gives an integer, registered with the operation itself: decoded from
// r_op it stood in front of the right shifter's distance in S_SETUP, where the shift, its sticky bit and X's select follow.
// Check "P2I OPTOI" (simulation). +p2i_optoi_break=1 (simulation only, a broken version for it): not for 64-bit integers.
reg  op_toi_r;
wire op_toi  = op_toi_r;
reg  optoi_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_optoi_break")) optoi_break_sim = 1'b1;
always @(posedge clk)
    if (rst_n && (state != S_IDLE) && (op_toi !== ((r_op == OP_TOI16) || (r_op == OP_TOI32) || (r_op == OP_TOI64))))
        $fatal(1, "P2I OPTOI MISMATCH: to an integer %b, operation %0d (state %0d)", op_toi, r_op, state);
// synthesis translate_on
wire op_cmp  = (r_op == OP_CMP) || (r_op == OP_UCMP);
wire unsup   = ca_unsup || (two_ops && cb_unsup);
wire s_de    = ca_den || (two_ops && cb_den && (xcls_break_sim != 2'd3)) || r_dein;    // P2i Lab (xcls): what r_de was loaded with

// NaN propagation of SoftFloat's 8086 specialization (B = 0 for one operand):
// a signaling NaN gives IE; with one NaN, or one signaling and one quiet NaN, the
// result is known at once; two NaNs of the same kind need their significands compared
wire nb_nan   = two_ops && cb_nan;
wire nb_snan  = two_ops && cb_snan;
wire nan_case = ca_nan || nb_nan;
wire nan_inv  = ca_snan || nb_snan;
wire nan_cmp  = ca_nan && nb_nan && (ca_snan == nb_snan);
wire nan_b    = (ca_snan && !nb_snan) ? nb_nan : (nb_snan && !ca_snan) ? !ca_nan : !ca_nan;

// effective signs
wire sb_eff   = r_sb ^ (r_op == OP_SUB);
wire sign_xor = r_sign ^ r_sb;

// the registered operands: significands in X and Y, FLD m32 / m64 fields in X
wire [63:0] sig_a = X[66:3];
wire [63:0] sig_b = Y[66:3];
wire        f32_s = X[34];
wire [7:0]  f32_e = X[33:26];
wire [22:0] f32_f = X[25:3];
wire        f64_s = X[66];
wire [10:0] f64_e = X[65:55];
wire [51:0] f64_f = X[54:3];

// effective exponent of a finite operand: exponent field 0 means 1 (no hidden bit)
// P2i Lab (xexp, timing only, 2026-12-17): the effective exponent differs from the field in bit 0 alone, registered with it
// (r_ea_b0, r_eb_b0). The two differences tell by their borrow which exponent is the larger one, and each of them is tested for
// 64 and more and for 68 and more by itself (xd6, xd3): the larger one chooses last, in one gate. (A compare, then the
// difference's select, then the limit of 68 stood one behind the other in front of S_SETUP's shifter.) Check "P2I XEXP",
// below the shifter. +p2i_xexp_break=N (simulation only, broken versions for it): 1, an exponent field of 0 counts as 0; 2, a
// distance above 67 is not limited; 3, the difference of equal exponents goes the other way.
reg                r_ea_b0, r_eb_b0;
reg [1:0]          xexp_break_sim = 2'd0;
// synthesis translate_off
integer            xexp_bv;
initial begin
    xexp_bv = 0;
    if ($value$plusargs("p2i_xexp_break=%d", xexp_bv)) xexp_break_sim = xexp_bv[1:0];
end
// synthesis translate_on
wire signed [17:0] ea_eff = $signed({ 3'd0, r_ea[14:1], (xexp_break_sim == 2'd1) ? r_ea[0] : r_ea_b0 });
wire signed [17:0] eb_eff = $signed({ 3'd0, r_eb[14:1], (xexp_break_sim == 2'd1) ? r_eb[0] : r_eb_b0 });
wire [15:0]        xd_ab  = { 1'b0, ea_eff[14:0] } - { 1'b0, eb_eff[14:0] };
wire [15:0]        xd_ba  = { 1'b0, eb_eff[14:0] } - { 1'b0, ea_eff[14:0] };
wire               e_ge   = !xd_ab[15];
wire signed [17:0] e_ad   = $signed({ 3'd0, e_ge ? xd_ab[14:0] : xd_ba[14:0] });
function xd6;                                              // a distance of 64 and more
    input [14:0] d;
    xd6 = (d[14:6] != 9'd0);
endfunction
function [3:0] xd3;                                        // the shifter's low four bits: those of 68 from there on
    input [14:0] d;
    input        lim;
    xd3 = (((d[14:7] != 8'd0) || (d[6] && (d[5:2] != 4'd0))) && lim) ? 4'd4 : d[3:0];
endfunction
wire signed [17:0] e_int  = 18'sh403E - ea_eff;        // FIST / FRNDINT right shift

// FSCALE: the factor trunc(b), its magnitude saturated at 65536 (a larger factor gives the
// same results: every finite result has overflowed or underflowed by then)
wire [14:0] sc_d   = 15'h400E - r_eb;
wire [16:0] sc_mag = (r_eb >= 15'h400F) ? 17'h10000 : (r_eb < 15'h3FFF) ? 17'd0 :
                     { 1'b0, sig_b[63:48] >> sc_d[3:0] };
wire signed [17:0] sc_n = r_sb ? -$signed({ 1'b0, sc_mag }) : $signed({ 1'b0, sc_mag });

wire is_toi = op_toi;

//------------------------------------------------------------------------------ rounding

wire        rn   = (r_rc == 2'd0);
// directed mode that rounds this sign away from zero (down for negative, up for positive)
wire        rdir = r_sign ? (r_rc == 2'd1) : (r_rc == 2'd2);
wire        p80  = (r_pc == 2'd3) || (r_pc == 2'd1);
wire        p32  = (r_pc == 2'd0);
// rounding bits in the 68-bit frame: below bit 3 (64 bits), 14 (53 bits) or 43 (24 bits)
wire [67:0] rnd_mask = p80 ? 68'h7 : p32 ? 68'h7FFFFFFFFFF : 68'h3FFF;
wire [67:0] rnd_half = p80 ? 68'h4 : p32 ? 68'h40000000000 : 68'h2000;
wire [67:0] rnd_lsb  = p80 ? 68'h8 : p32 ? 68'h80000000000 : 68'h4000;
wire [67:0] rnd_inc  = rn ? rnd_half : (rdir ? rnd_mask : 68'd0);

// R11 (P2i Lab): a division or a square root stops at the precision control: 25 quotient / root
// bits at PC = 24 (the 24 bits and the rounding bit), 54 at PC = 53, 65 at 64 bits and at the
// reserved PC = 1 (as before). S_DIV_END / S_SQRT_END put them at the top of the significand,
// zeros below, and the rest in the sticky bit: the remainder not zero, and for a root also the
// radicand bits not read yet (X[66:0]; zero after 65 steps). The exact quotient or root is above
// the bits computed exactly when that sticky bit is set, and every bit below the rounding bit
// only counts through that OR (rounding, a tiny result's shift with sticky, PE, C1): the same
// results as the 65 bits, 40 steps fewer at PC = 24, 11 at PC = 53. FPREM / FPREM1 / TRED keep
// their own count (op_prem); the microcode and the conversions run at PC = 3.
wire        r11_24   = !r11_off_sim && (r_pc == 2'd0);
wire        r11_53   = !r11_off_sim && (r_pc == 2'd2);
wire        r11_b2   = (r11_break_sim == 2'd2);
wire [6:0]  r11_last = r11_24 ? (r11_b2 ? 7'd23 : 7'd24) : r11_53 ? (r11_b2 ? 7'd52 : 7'd53) : 7'd64;
wire        r11_rem  = (R != 68'd0) && !((r11_break_sim == 2'd1) && (r11_24 || r11_53));
wire        r11_rad  = (state == S_SQRT_END) && (X[66:0] != 67'd0) && (r11_break_sim != 2'd3);
wire        r11_st   = r11_rem || r11_rad;
wire        x_half   = |(X & rnd_half);
wire        x_below  = |(X & (rnd_mask >> 1));
wire        x_lsb    = |(X & rnd_lsb);
wire        x_rnz    = |(X & rnd_mask);
wire        x_tie    = rn && x_half && !x_below;
wire        x_c1     = rn ? (x_half && (x_below || x_lsb)) : (rdir && x_rnz);

// after the increment (R = X + inc)
wire        rnd_carry = R[67];
wire signed [17:0] e_after = r_exp + (rnd_carry ? 18'sd1 : 18'sd0);
wire [63:0] sig_mask = p80 ? 64'd0 : p32 ? 64'h000000FFFFFFFFFF : 64'h00000000000007FF;
wire [63:0] sig_lsb  = p80 ? 64'd1 : p32 ? 64'h0000010000000000 : 64'h0000000000000800;
wire [63:0] r_sigf   = rnd_carry ? SIG_ONE :
                       (R[66:3] & ~sig_mask & ~(r_tie ? sig_lsb : 64'd0));
wire        now_tiny = (r_exp < 18'sd0) || !rnd_carry;      // meaningful when r_exp <= 0
// largest biased exponent of the result format (r_exp is rebased for f32 and f64)
wire signed [17:0] r_emax = (r_fmt == FMT_F32) ? 18'sh000FE :
                            (r_fmt == FMT_F64) ? 18'sh007FE : 18'sh07FFE;
// unmasked overflow or underflow to a register: exponent moved by 24576
wire        wrap_ok = (r_fmt == FMT_EXT) && ((r_op <= OP_SQRT) || (r_op == OP_SCALE) || op_prem);
wire [17:0] den_dist = clamp68(18'sd1 - r_exp);
// R20 (P2i Lab): the early result of S_RND2, for a result in range (S_RND2's last branch, where R5
// packs it). S_RND1 registers the decisions that do not depend on the rounding carry: in range
// without a carry when 0 < r_exp <= emax, with a carry (exponent + 1) when 0 <= r_exp < emax; never
// for FIST, the first pass of FRNDINT, the second rounding of a tiny result, FPREM (S_OUT)
wire        e20_other = is_toi || ((r_op == OP_RNDINT) && !r_pass2) || r_den || op_prem ||
                        r5_off_sim || r20_off_sim;
`ifndef P2I_CORE_FAST
assign early = r_in2 && (rnd_carry ? r_ea1 : r_ea0);
assign z_n   = pack(r_fmt, r_sign,
                    (rnd_carry && !r5_break_sim && (r20_break_sim != 2'd1)) ? r_expp : r_exp[14:0], r_sigf);
assign fl_n  = { r_ie, r_ze, 1'b0, 1'b0, (r_rnz || r_pe1) && (r20_break_sim != 2'd2), r_de, r_c1r || r_c1 };
`endif
// R24 (P2i Lab, toi1): at Fast, FIST's S_RND2 also does S_TOINT's work, the range check and the two's
// complement of the rounded magnitude r_sigf (FIST rounds at 64 bits with no carry out: r_sigf is R
// with bit 3 cleared for a tie), and gives done from there: one cycle less
wire        t1_go  = r_fast && !t1_off_sim && is_toi && (state == S_RND2);
wire [63:0] t1_m   = r_sigf;
wire        t1_ovf =
    (r_op == OP_TOI16) ? ((t1_m[63:15] != 49'd0) && !(r_sign && (t1_m == 64'h0000000000008000))) :
    (r_op == OP_TOI32) ? ((t1_m[63:31] != 33'd0) && !(r_sign && (t1_m == 64'h0000000080000000))) :
                         (t1_m[63] && !(r_sign && (t1_m == 64'h8000000000000000)));

//------------------------------------------------------------------------------ shared units

// main adder: p + q or p - q (68 bits); for a subtraction add_r[68] = 1 means p >= q
reg [67:0] add_p, add_q;
reg        add_sub;
always @(*) begin
    add_p   = X;
    add_q   = Y;
    add_sub = r_sub;
    case (state)
    S_SETUP, S_DIVSET: begin add_p = X; add_q = Y; add_sub = 1'b1; end
    S_DIV:    begin add_p = R; add_q = Y; add_sub = 1'b1; end
    S_SQRT:   begin add_p = { R[65:0], X[66:65] }; add_q = { 1'b0, Q[64:0], 2'b01 }; add_sub = 1'b1; end
`ifndef P2I_CORE_FAST
    S_RND1:   begin add_p = X; add_q = rnd_inc; add_sub = 1'b0; end           // (the Fast core: rm_sum, below)
`endif
    S_PREM1RND: begin add_p = { R[66:0], 1'b0 }; add_q = Y; add_sub = 1'b1; end
    S_PREM1SUB: begin add_p = Y; add_q = R; add_sub = 1'b1; end
    S_NEG, S_TOINT, S_ADDNEG: begin add_p = 68'd0; add_q = X; add_sub = 1'b1; end
    // R24: FIST's two's complement in S_RND2, 0 - { 1'b0, r_sigf, 3'b000 } (R, its bit 3 cleared for
    // a tie: the operand R of S_PREM1SUB with four bits changed)
    S_RND2:   if (t1_go) begin add_p = 68'd0; add_q = { R[67:4], R[3] && !r_tie, 3'b000 }; add_sub = 1'b1; end
    default: ;                       // S_ADD: X +- Y
    endcase
end
wire [68:0] add_r  = { 1'b0, add_p } + { 1'b0, add_sub ? ~add_q : add_q } + { 68'd0, add_sub };
wire        add_z  = (add_r[67:0] == 68'd0);

// R25 (P2i Lab, rnd1m): at Fast, S_RND1 also does S_RND2's last branch (a result in range: R5 and
// R20) on the adder's output add_r = X + rnd_inc: the significand rounded at the precision (the
// tie's lsb cleared, SIG_ONE for a carry out), the exponent + the carry, PE and C1 from X (x_rnz,
// x_c1), and done from there with early in that cycle: fpu_core writes the result back and may take
// the next command in it (R19), one cycle less for every rounded result in range. The decision does
// not wait for the adder: r_rmb, registered in the cycle before S_RND1, says that r_exp was in
// [2000h, 5FFFh] then, and the states that go to S_RND1 move r_exp by +1 at most (S_ADD's and
// S_NORM's carry) or down by 63 at most (S_NORM's shift, S_MUL_END, R18, S_M27; S_DIV / S_SQRT's
// end keep it): 0 < r_exp < 7FFEh in S_RND1, in range with or without the carry, in the extended
// format (r_fmt is FMT_EXT for these operations). r_rmgo, from the start: add, sub, mul, div, sqrt
// (FIST, FRNDINT, FPREM, FSCALE and the conversions keep S_RND2), not with +p2i_r5_off /
// +p2i_r20_off; r_den: never for a tiny result's second rounding. With r_rmb registered, rm_go
// is a state decode and one register: early stays as short as R20's.
`ifdef P2I_CORE_FAST
reg         r_rmgo;               // R25: this operation may finish in S_RND1 (from the start)
reg         r_rmb;                // R25: ...and r_exp was in [2000h, 5FFFh] in the cycle before
always @(posedge clk)
    r_rmb <= r_rmgo && !r_den && ((r_exp[17:13] == 5'd1) || (r_exp[17:13] == 5'd2) ||
                                  ((rm_break_sim == 3'd4) && (r_exp[17:13] == 5'd0)));
wire        rm_go   = r_rmb && (state == S_RND1);
// P2i Lab (rndadd, timing only, 2026-12-22): the rounding of S_RND1, X + rnd_inc, was on the main adder: the state's choice of the
// operands (four gates) in front of the 68 bits, then the result's way out through fpu_core in the same clock. It has an adder of its
// own now, behind registers and one gate; the main adder has one operand less to choose from, and nothing reads it in S_RND1.
// Check "P2I RNDADD". +p2i_rndadd_break (simulation only, a broken version for it): the increment's top bit at PC = 24 is lost.
reg         rndadd_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rndadd_break")) rndadd_break_sim = 1'b1;
// synthesis translate_on
wire [67:0] rm_sum  = X + { rnd_inc[67:43], rnd_inc[42] && !rndadd_break_sim, rnd_inc[41:0] };
// synthesis translate_off
integer p2i_rndadd_n = 0;
always @(posedge clk)
    if (rst_n && (state == S_RND1)) begin
        if (rm_sum !== X + rnd_inc)
            $fatal(1, "P2I RNDADD MISMATCH: %h rounded to %h, by the increment %h to %h", X, rm_sum, rnd_inc, X + rnd_inc);
        p2i_rndadd_n = p2i_rndadd_n + 1;
    end
final $display("[z486] rndadd coverage: results rounded in S_RND1 %0d", p2i_rndadd_n);
// synthesis translate_on
wire        rm_cy   = rm_sum[67] && (rm_break_sim != 3'd2);
wire [63:0] rm_sigf = rm_cy ? SIG_ONE :
                      (rm_sum[66:3] & ~sig_mask & ~((x_tie && (rm_break_sim != 3'd1)) ? sig_lsb : 64'd0));      // (rndadd)
wire [14:0] rm_exp  = rm_cy ? (r_exp[14:0] + 15'd1) : r_exp[14:0];
wire [79:0] rm_z    = { r_sign, rm_exp, rm_sigf };      // pack(FMT_EXT, ...)
wire [6:0]  rm_fl   = { r_ie, r_ze, 1'b0, 1'b0, (x_rnz || r_pe1) && (rm_break_sim != 3'd3), r_de,
                        x_c1 || r_c1 };
assign early = (r_in2 && (rnd_carry ? r_ea1 : r_ea0)) || rm_go;
assign z_n   = rm_go ? rm_z :
               pack(r_fmt, r_sign,
                    (rnd_carry && !r5_break_sim && (r20_break_sim != 2'd1)) ? r_expp : r_exp[14:0], r_sigf);
assign fl_n  = rm_go ? rm_fl :
               { r_ie, r_ze, 1'b0, 1'b0, (r_rnz || r_pe1) && (r20_break_sim != 2'd2), r_de, r_c1r || r_c1 };
`endif

// right shifter (R17, P2i Lab): the whole distance r_dist (at most 68) in one cycle, first
// 16 x r_dist[5:4] positions (64 when r_dist[6]: r_dist is then 64 to 68), then r_dist[3:0];
// every bit shifted out goes into the sticky bit 0. +p2i_r17_off: amt_r (0 to 15) positions
// per cycle, as before
// R23 (P2i Lab, setsh): at Fast, S_SETUP itself shifts as S_ALIGN / S_DEN would in the next cycle, by
// the distance of the registered exponents (e_ad, the operand with the smaller exponent, for add /
// sub; e_int, FIST's integer part) in R17's one-cycle shifter: add / sub go on to S_ADD, FIST to
// S_RND1, one cycle less (not with +p2i_r17_off, whose shifts take several cycles)
wire        sh_set   = r_fast && !sh_off_sim && !r17_off_sim && (state == S_SETUP);
// (xexp: three distances, FIST's and the two of an addition; the larger exponent is known last)
wire [14:0] xd_i     = 15'h403E - ea_eff[14:0] + ((sh_break_sim == 2'd2) ? 15'd1 : 15'd0);
wire        xd_lim   = (xexp_break_sim != 2'd2);
wire        xd_set   = sh_set && !r17_off_sim;
wire [6:0]  xd_oth   = !xd_set ? (r17_off_sim ? { 3'd0, amt_r } : r_dist[6:0])            // no addition in S_SETUP
                               : { xd6(xd_i), xd_i[5:4], xd3(xd_i, xd_lim) };
(* keep *) wire xd_add = xd_set && !op_toi;
wire [6:0]  xd_sab   = xd_add ? { xd6(xd_ab[14:0]), xd_ab[5:4], xd3(xd_ab[14:0], xd_lim) } : xd_oth;
wire [6:0]  xd_sba   = xd_add ? { xd6(xd_ba[14:0]), xd_ba[5:4], xd3(xd_ba[14:0], xd_lim) } : xd_oth;
wire [6:0]  rsh_d    = e_ge ? xd_sab : xd_sba;
(* keep *) wire rsh_iny = (state == S_ALIGN) || (xd_add && ((xexp_break_sim == 2'd3) ? (e_ge && (xd_ab != 16'd0)) : e_ge));
wire [67:0] rsh_in   = rsh_iny ? Y : X;
// synthesis translate_off
wire signed [17:0] p2i_xe_a  = (r_ea == 15'd0) ? 18'sd1 : $signed({ 3'd0, r_ea });
wire signed [17:0] p2i_xe_b  = (r_eb == 15'd0) ? 18'sd1 : $signed({ 3'd0, r_eb });
wire               p2i_xe_ge = (p2i_xe_a >= p2i_xe_b);
wire signed [17:0] p2i_xe_ad = p2i_xe_ge ? (p2i_xe_a - p2i_xe_b) : (p2i_xe_b - p2i_xe_a);
wire signed [17:0] p2i_xe_i  = 18'sh403E - p2i_xe_a;
wire [17:0]        p2i_xe_sd = op_toi ? clamp68(p2i_xe_i + ((sh_break_sim == 2'd2) ? 18'sd1 : 18'sd0)) : clamp68(p2i_xe_ad);
wire [6:0]         p2i_xe_d  = r17_off_sim ? { 3'd0, amt_r } : sh_set ? p2i_xe_sd[6:0] : r_dist[6:0];
longint p2i_xe_n = 0, p2i_xe_z_n = 0, p2i_xe_l_n = 0, p2i_xe_i_n = 0;
always @(posedge clk) if (rst_n && (state != S_IDLE)) begin
    if ((ea_eff !== p2i_xe_a) || (eb_eff !== p2i_xe_b))
        $fatal(1, "P2I XEXP MISMATCH: effective exponents %05x %05x, the fields' %05x %05x", ea_eff, eb_eff, p2i_xe_a, p2i_xe_b);
    if ((state == S_SETUP) && ((e_ge !== p2i_xe_ge) || (e_ad !== p2i_xe_ad)))
        $fatal(1, "P2I XEXP MISMATCH: %b %05x, the exponents' %b %05x", e_ge, e_ad, p2i_xe_ge, p2i_xe_ad);
    if (!(sh_set && op_toi && (p2i_xe_a > 18'sh403E)) &&
        ((rsh_d[6] !== p2i_xe_d[6]) || (rsh_d[3:0] !== p2i_xe_d[3:0]) || (!rsh_d[6] && (rsh_d[5:4] !== p2i_xe_d[5:4]))))
        $fatal(1, "P2I XEXP MISMATCH: shift by %02x, it was %02x (state %0d, FIST %b)", rsh_d, p2i_xe_d, state, op_toi);
    if (rsh_iny !== ((state == S_ALIGN) || (sh_set && !op_toi && p2i_xe_ge)))
        $fatal(1, "P2I XEXP MISMATCH: the second operand is shifted %b", rsh_iny);
    if (sh_set && !op_toi && (r_op <= OP_SUB)) begin
        p2i_xe_n <= p2i_xe_n + 1;
        if ((r_ea == 15'd0) || (r_eb == 15'd0)) p2i_xe_z_n <= p2i_xe_z_n + 1;
        if (p2i_xe_ad > 18'sd67) p2i_xe_l_n <= p2i_xe_l_n + 1;
    end
    if (sh_set && op_toi) p2i_xe_i_n <= p2i_xe_i_n + 1;
end
final $display("[fpu_arith] xexp coverage: additions %0d, with an exponent of 0 %0d, 68 or more apart %0d, FIST %0d",
               p2i_xe_n, p2i_xe_z_n, p2i_xe_l_n, p2i_xe_i_n);
// synthesis translate_on
wire [67:0] rsh_c    = rsh_d[6]             ? { 64'd0, rsh_in[67:64] } :
                       (rsh_d[5:4] == 2'd3) ? { 48'd0, rsh_in[67:48] } :
                       (rsh_d[5:4] == 2'd2) ? { 32'd0, rsh_in[67:32] } :
                       (rsh_d[5:4] == 2'd1) ? { 16'd0, rsh_in[67:16] } : rsh_in;
wire        rsh_cs   = (r17_break_sim == 3'd4) ? 1'b0 :
                       rsh_d[6]             ? |rsh_in[63:0] :
                       (rsh_d[5:4] == 2'd3) ? |rsh_in[47:0] :
                       (rsh_d[5:4] == 2'd2) ? |rsh_in[31:0] :
                       (rsh_d[5:4] == 2'd1) ? |rsh_in[15:0] : 1'b0;
wire [67:0] rsh_val  = rsh_c >> rsh_d[3:0];
wire [14:0] rsh_low  = 15'h7FFF >> (4'd15 - rsh_d[3:0]);
wire        rsh_stk  = |(rsh_c[14:0] & rsh_low);
wire [67:0] rsh_out  = { rsh_val[67:1], rsh_val[0] | ((rsh_stk | rsh_cs) && !(sh_set && (sh_break_sim == 2'd1))) };
wire [17:0] rsh_left = r_dist - { 11'd0, rsh_d };
wire        rsh_last = !r17_off_sim || (r_dist <= 18'd15);     // last step of S_ALIGN / S_DEN

// left shifter toward bit 66 (R17, P2i Lab): 16, 32 or 48 positions when bits 66:51 are zero
// (one per zero 16-bit group from the top), else lzc15(bits 66:52) positions, which leaves the
// leading one at bit 66 (bits 66:52 zero: the one is bit 51, 15 positions). +p2i_r17_off: 15
// positions while bits 66:52 are zero, else the counted lz_r after a count cycle, as before
wire [67:0] lsh_in   = norm_y ? Y : X;
wire        lsh_top0 = (lsh_in[66:52] == 15'd0);
wire        lsh_g1   = !r17_off_sim && (lsh_in[66:51] == 16'd0);
wire        lsh_g2   = lsh_g1 && (lsh_in[50:35] == 16'd0);
wire        lsh_g3   = lsh_g2 && (lsh_in[34:19] == 16'd0);
wire [3:0]  lsh_cnt  = lzc15(lsh_in[66:52]);
wire [3:0]  lsh_f    = r17_off_sim ? (lsh_top0 ? 4'd15 : lz_r) : lsh_cnt;
wire [5:0]  lsh_amt  = lsh_g3 ? 6'd48 : lsh_g2 ? 6'd32 : lsh_g1 ? 6'd16 : { 2'd0, lsh_f };
// the exponent's share (+p2i_r17_break=3: 16 for a shift of 32)
wire [5:0]  lsh_eamt = ((r17_break_sim == 3'd3) && lsh_g2 && !lsh_g3) ? 6'd16 : lsh_amt;
wire [67:0] lsh_out  = lsh_g3 ? { lsh_in[19:0], 48'd0 } : lsh_g2 ? { lsh_in[35:0], 32'd0 } :
                       lsh_g1 ? { lsh_in[51:0], 16'd0 } : (lsh_in << lsh_f);
wire        lsh_go   = !r17_off_sim || lsh_top0 || lz_ok;      // shift this cycle (else count)
wire        lsh_fine = !r17_off_sim && !lsh_g1;                // R17: this shift normalizes

// M4 (area, P2i Lab): one packer for S_NORM's three packs (R17: an exact zero, an exact value with
// its leading one at bit 66, a value that this cycle's left shift normalizes) and for S_OUT's, in
// place of four: z's input multiplexer had each of them in its three formats. S_RND2's pack (R5)
// is z_n (R20: the same value, its exponent r_expp = r_exp + 1 from S_RND1 when the rounding
// carries). In S_NORM a zero X is the zero branch (X[67] clear), and the left shift of a zero
// is zero.
wire        pk_norm = (state == S_NORM);
wire        pk_zero = pk_norm && (X == 68'd0);
wire        pk_s    = pk_zero ? ((r17_break_sim == 3'd5) ? 1'b0 : r_sub ? (r_rc == 2'd1) : r_sign) : r_sign;
wire [14:0] pk_e    = !pk_norm ? r_exp[14:0] :
                      pk_zero  ? 15'd0 :
                      X[66]    ? (((r_op == OP_XTRACT) ? 15'h3FFF : r_exp[14:0]) +
                                  ((r17_break_sim == 3'd1) ? 15'd1 : 15'd0)) :
                                 (r_exp[14:0] - (m4_break_sim ? 15'd0 : { 11'd0, lsh_cnt }) +
                                  ((r17_break_sim == 3'd2) ? 15'd1 : 15'd0));
wire [63:0] pk_m    = (pk_norm && !X[66]) ? lsh_out[66:3] : X[66:3];
wire [79:0] pk      = pack(r_fmt, pk_s, pk_e, pk_m);

// multiplier: significand x 16 bits of the multiplier, as three DSP products. The multiplier's
// significand Y[66:3] is read in chunks of 16 bits, chunk k = Y[16k+18:16k+3] (the guard bits
// Y[2:0] are zero and not read). Low chunks that are zero add nothing (the accumulator starts at
// 0 and stays 0, nothing reaches the sticky bit): the passes start at the lowest non-zero chunk
// mul_k0 (Y is normal on entering S_MUL: chunk 3 holds its integer bit)
wire [1:0]  mul_k0    = (Y[50:3] == 48'd0) ? 2'd3 : (Y[34:3] == 32'd0) ? 2'd2 :
                        (Y[18:3] == 16'd0) ? 2'd1 : 2'd0;
// the chunk loaded into chunk_r: the first one on entering S_MUL, then the next one
wire [1:0]  mul_ci    = (state == S_MUL) ? (count[1:0] + 2'd1) : mul_k0;
wire [15:0] mul_chunk = (mul_ci == 2'd0) ? Y[18:3] :
                        (mul_ci == 2'd1) ? Y[34:19] :
                        (mul_ci == 2'd2) ? Y[50:35] : Y[66:51];
wire [42:0] mul_p0 = mul_a[26:0]  * chunk_r;
wire [42:0] mul_p1 = mul_a[53:27] * chunk_r;
wire [25:0] mul_p2 = mul_a[63:54] * chunk_r;
// accumulation: (acc >> 16) + the 64 x 16 partial product in one three-input add (the products
// of significand bits 26:0 and 63:54, at bits 42:0 and 79:54, do not overlap)
wire [79:0] mul_acc = { 16'd0, acc[79:16] } + { p2_r, 11'd0, p0_r } + { 10'd0, p1_r, 27'd0 };
// R18 (P2i Lab): the sticky bits of S_MUL_END, which adds the last chunk (+p2i_r18_break: without
// the bits that add shifts out)
wire        me_stk  = mul_stk || (!r18_break_sim && (acc[15:0] != 16'd0));
// R22 (P2i Lab, mul27): at Fast, two normal significands of at most 27 bits (bits 36:0 zero: X[39:3],
// Y[39:3]; m32 operands, results rounded at PC 24, short integers) are multiplied by one 27 x 27 DSP
// product, registered every cycle at Fast (p27_r; S_M27 reads the one of S_SETUP, where X and Y stay;
// the enable r_fast lets synthesis drop the DSP from the 486 core, where r_fast is always 0). The
// product has at most 54 bits: exact, every bit below it zero. S_M27 normalizes it into X as
// S_MUL_END would (the same X and exponent), then S_RND1: S_M27 in place of two S_MUL and S_MUL_END
wire        m27_ok  = r_fast && !m27_off_sim && (X[39:3] == 37'd0) && (Y[39:3] == 37'd0);
wire [53:0] mul_p27 = X[66:40] * Y[66:40];
// R27 (P2i Lab, mswap, the Fast core, 2026-12-12): the multiplier passes over Y's chunks from its lowest
// non-zero one, so the operand whose significand has more low zero chunks is the better Y: at Fast, when
// X has more (mx_k0 > mul_k0) and the product does not take S_M27, S_SETUP swaps them on entering S_MUL
// (mul_a = Y's significand, Y = X, the chunks from mx_k0). The product, its exponent (ea + eb), sign
// and sticky bits are the same; Y is read in S_MUL only (the chunks): S_MUL_END, the rounding and the
// output read X. WinPlay3's 80486 Class synthesis loop multiplies an FLD m32 value (24 bits: 2 passes)
// by an m64 coefficient (53 bits: 4 passes): 4 -> 2 passes. Not in S_NORMA / S_NORMB (a denormal
// operand). +p2i_mswap_off (simulation): as before; +p2i_mswap_break (a broken version for the checks):
// Y kept, so the passes after the first read the old Y's chunks (wrong products).
reg mswap_off_sim = 1'b0;
reg mswap_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_mswap_off")) mswap_off_sim = 1'b1;
    if ($test$plusargs("p2i_mswap_break")) mswap_break_sim = 1'b1;
end
int p2i_mswap_n   = 0;          // coverage: products swapped
int p2i_mswap_mul = 0;          // products of two normal significands started by S_SETUP
int p2i_mswap_m27 = 0;          // of which through S_M27
final $display("[z486] mswap coverage: %0d of %0d products of two normal significands swapped (%0d through S_M27)",
               p2i_mswap_n, p2i_mswap_mul, p2i_mswap_m27);
// synthesis translate_on
wire [1:0]  mx_k0    = (X[50:3] == 48'd0) ? 2'd3 : (X[34:3] == 32'd0) ? 2'd2 :
                       (X[18:3] == 16'd0) ? 2'd1 : 2'd0;
wire [15:0] mx_chunk = (mx_k0 == 2'd0) ? X[18:3] :
                       (mx_k0 == 2'd1) ? X[34:19] :
                       (mx_k0 == 2'd2) ? X[50:35] : X[66:51];
wire        mul_swap = r_fast && !mswap_off_sim && !m27_ok && (mx_k0 > mul_k0);
// R28 (P2i Lab, mul1, the Fast core, 2026-12-12): the products of the multiplier's first chunk in
// S_SETUP, one cycle less for every product through S_MUL. The start cycle loads the DSP input
// registers from the operands as S_SETUP would choose them (ms_*: R27's swap and the first chunk,
// from the inputs ma / mb, which X and Y take in that cycle: the same choice as mul_swap's whenever
// the product does not take S_M27); S_SETUP registers the products of that chunk (p0_r..p2_r), loads
// the next one and goes to S_MUL at count k0 + 1 with mul_v set (S_MUL's first cycle accumulates
// them), or to S_MUL_END for a multiplier of one chunk (k0 = 3). The start's load is harmless for
// every other operation: S_SETUP (R28 off), S_NORMA and S_NORMB load mul_a and chunk_r again before
// S_MUL. Not with +p2i_r18_off (its S_MUL accumulates chunk 3 itself). +p2i_mul1_off (simulation):
// as before; +p2i_mul1_break (a broken version for the checks): S_SETUP loads the first chunk again
// in place of the next one; +p2i_mul1_nosw (another broken version): the start cycle never swaps.
// R28-CHECK (simulation): in S_SETUP, mul_a and chunk_r are the multiplicand and the first chunk
// that S_SETUP chooses.
reg mul1_off_sim = 1'b0;
reg mul1_break_sim = 1'b0;
reg mul1_nosw_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_mul1_off")) mul1_off_sim = 1'b1;
    if ($test$plusargs("p2i_mul1_break")) mul1_break_sim = 1'b1;
    if ($test$plusargs("p2i_mul1_nosw")) mul1_nosw_sim = 1'b1;
end
int p2i_mul1_n = 0;             // coverage: products started by R28
final $display("[z486] mul1 coverage: %0d products with their first chunk in S_SETUP", p2i_mul1_n);
// synthesis translate_on
// ksel (P2i Lab, timing, 2026-12-16): the counts come from fpu_core, which finds them on each source of
// an operand, beside the selects that make a and b, not behind them: those selects, two 48-bit zero
// tests, their compare and the chunk's multiplexer, in one cycle, were the longest paths of the Fast
// core (kit trial z486m-fast62-s1: 149 of the 200 worst ones, -6.02 ns). P2I KSEL MISMATCH
// (simulation): a count differs from the one found on ma / mb in the start cycle of a multiplication.
`ifdef P2I_CORE_FAST
wire [1:0]  ms_kx    = kz_a;
wire [1:0]  ms_ky    = kz_b;
// synthesis translate_off
wire [1:0]  ms_kxc   = (ma[47:0] == 48'd0) ? 2'd3 : (ma[31:0] == 32'd0) ? 2'd2 :
                       (ma[15:0] == 16'd0) ? 2'd1 : 2'd0;
wire [1:0]  ms_kyc   = (mb[47:0] == 48'd0) ? 2'd3 : (mb[31:0] == 32'd0) ? 2'd2 :
                       (mb[15:0] == 16'd0) ? 2'd1 : 2'd0;
int ksel_n = 0, ksel_nz = 0, ksel_bad = 0;
always @(posedge clk)
    if (rst_n && start && fast && (op == OP_MUL)) begin
        ksel_n <= ksel_n + 1;
        if (kz_a != kz_b) ksel_nz <= ksel_nz + 1;
        if ((kz_a != ms_kxc) || (kz_b != ms_kyc)) begin
            ksel_bad <= ksel_bad + 1;
            if (ksel_bad < 5)
                $display("P2I KSEL MISMATCH t=%0t: counts %0d %0d, the operands give %0d %0d (%h x %h)",
                         $time, kz_a, kz_b, ms_kxc, ms_kyc, ma, mb);
        end
    end
final $display("[z486] ksel coverage: %0d multiplications started, %0d with different counts, %0d wrong counts", ksel_n, ksel_nz, ksel_bad);
// synthesis translate_on
`else
wire [1:0]  ms_kx    = (ma[47:0] == 48'd0) ? 2'd3 : (ma[31:0] == 32'd0) ? 2'd2 :
                       (ma[15:0] == 16'd0) ? 2'd1 : 2'd0;
wire [1:0]  ms_ky    = (mb[47:0] == 48'd0) ? 2'd3 : (mb[31:0] == 32'd0) ? 2'd2 :
                       (mb[15:0] == 16'd0) ? 2'd1 : 2'd0;
`endif
wire        ms_swap  = fast && !mswap_off_sim && !mul1_nosw_sim && (ms_kx > ms_ky);
wire [15:0] ms_cx    = (ms_kx == 2'd0) ? ma[15:0] : (ms_kx == 2'd1) ? ma[31:16] :
                       (ms_kx == 2'd2) ? ma[47:32] : ma[63:48];
wire [15:0] ms_cy    = (ms_ky == 2'd0) ? mb[15:0] : (ms_ky == 2'd1) ? mb[31:16] :
                       (ms_ky == 2'd2) ? mb[47:32] : mb[63:48];
wire        mul1_on  = r_fast && !mul1_off_sim && !r18_off_sim;
// the chunk after the first, of the multiplier S_SETUP keeps (Y) or takes (X, swapped)
wire [1:0]  my_k1     = mul_k0 + 2'd1;
wire [15:0] my_chunk1 = (my_k1 == 2'd0) ? Y[18:3] : (my_k1 == 2'd1) ? Y[34:19] :
                        (my_k1 == 2'd2) ? Y[50:35] : Y[66:51];
wire [1:0]  mx_k1     = mx_k0 + 2'd1;
wire [15:0] mx_chunk1 = (mx_k1 == 2'd0) ? X[18:3] : (mx_k1 == 2'd1) ? X[34:19] :
                        (mx_k1 == 2'd2) ? X[50:35] : X[66:51];
always @(posedge clk) if (r_fast) p27_r <= mul_p27;

// FIST range: positive up to 2^(n-1) - 1, negative up to 2^(n-1)
wire [63:0] toi_m = X[66:3];
wire toi_ovf =
    (r_op == OP_TOI16) ? ((toi_m[63:15] != 49'd0) && !(r_sign && (toi_m == 64'h0000000000008000))) :
    (r_op == OP_TOI32) ? ((toi_m[63:31] != 33'd0) && !(r_sign && (toi_m == 64'h0000000080000000))) :
                         (toi_m[63] && !(r_sign && (toi_m == 64'h8000000000000000)));

// compare, from the significand compare registered in S_SETUP and the exponent order
wire c_age = r_egt || (r_eeq && r_cge);             // |a| >= |b|
wire c_meq = r_eeq && r_caz;                        // |a| = |b|
wire c_eq  = !r_cun && (r_bz || ((r_sign == r_sb) && c_meq));
wire c_lt  = !r_cun && !c_eq && ((r_sign != r_sb) ? r_sign : (r_sign ? c_age : !c_age));
// R16 (P2i Lab): the same compare in S_SETUP, from the values S_SETUP registers for S_CMP (the
// operand classes, the exponent order, the significand compare of the adder)
wire s_cun = ca_nan || cb_nan;
wire s_age = (ea_eff > eb_eff) || ((ea_eff == eb_eff) && add_r[68]);
wire s_meq = (ea_eff == eb_eff) && add_z;
wire s_eq  = !s_cun && ((ca_zero && cb_zero) || ((r_sign == r_sb) && s_meq));
wire s_lt  = !s_cun && !s_eq && ((r_sign != r_sb) ? r_sign : (r_sign ? s_age : !s_age));
wire s_cie = (r_op == OP_CMP) ? s_cun : (ca_snan || cb_snan);
wire s_cde = (ca_den || cb_den || r_dein) && !s_cun;
// two NaNs of the same kind: the larger significand, then the sign rule of SoftFloat
wire nan_pick_b = !r_cge || (r_caz && (r_sign || !r_sb));

// a normalization ends: add/sub, FSCALE and FPREM go on to the rounding (FPREM: exact, but
// a tiny remainder is denormalized there), the exact conversions are packed
wire norm_round = (r_op == OP_ADD) || (r_op == OP_SUB) || (r_op == OP_SCALE) || op_prem;

//------------------------------------------------------------------------------ control

always @(posedge clk) begin
    if (!rst_n) begin
        state <= S_IDLE;
        busy  <= 1'b0;
        done  <= 1'b0;
        z_old     <= 80'd0;
        { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= 7'd0;
        f_q   <= 5'd0;
        zexp  <= 16'd0;
        r_in2 <= 1'b0;
    end else begin
        done  <= 1'b0;
        r_in2 <= 1'b0;
        case (state)
        S_IDLE: begin
            // register the operands and their classes
            // P2i Lab (idleload, timing only, 2026-12-17): in every idle clock, so that no operand bit waits for the start
            // (the last thing to be known: the instruction's class, the stack's empty bits): nothing reads these registers
            // while the unit is idle, and the start's clock loads what it always did. busy and the state wait for it.
            r_op     <= op;
            op_toi_r <= (op == OP_TOI16) || (op == OP_TOI32) || ((op == OP_TOI64) && !optoi_break_sim);     // P2i Lab (optoi)
            r_rc     <= rc;
            r_pc     <= pc;
            r_om     <= om;
            r_um     <= um;
            r_keep   <= keep_snan;
            r_sign   <= sa;
            r_sb     <= sb;
            r_ea     <= ea;
            r_eb     <= eb;
            r_ea_b0  <= ea[0] || (ea == 15'd0);            // P2i Lab (xexp)
            r_eb_b0  <= eb[0] || (eb == 15'd0);
            X        <= { 1'b0, ma, 3'b000 };
            Y        <= { 1'b0, mb, 3'b000 };
            ca_emax  <= (ea == 15'h7FFF);                  // P2i Lab (xcls)
            ca_ezero <= (ea == 15'd0);
`ifdef P2I_CORE_FAST
            // P2i Lab (x87pre, timing only, 2026-12-17): bits 47:0 are zero when three chunks are (ksel's count, made
            // beside the operands' selects); not told for a conversion's input, whose class nobody reads
            ca_z0    <= (kz_a == 2'd3);
            ca_z1    <= (ma[61:48] == 14'd0) || (xcls_break_sim == 2'd1);
`else
            ca_z0    <= (ma[31:0] == 32'd0);
            ca_z1    <= (ma[61:32] == 30'd0) || (xcls_break_sim == 2'd1);
`endif
            ca_m62   <= ma[62];
            ca_m63   <= ma[63];
            cb_emax  <= (eb == 15'h7FFF);
            cb_ezero <= (eb == 15'd0);
`ifdef P2I_CORE_FAST
            cb_z0    <= (kz_b == 2'd3);
            cb_z1    <= (mb[61:48] == 14'd0) || (xcls_break_sim == 2'd1);
`else
            cb_z0    <= (mb[31:0] == 32'd0);
            cb_z1    <= (mb[61:32] == 30'd0) || (xcls_break_sim == 2'd1);
`endif
            cb_m62   <= mb[62];
            cb_m63   <= mb[63];
            // FLD m32 / m64 operand
            // P2i Lab (x87pre): from the memory operand itself, not from behind the selects of a
            cf_emax  <= f32_c ? (fm[62:55] == 8'hFF)  : (fm[62:52] == 11'h7FF);
            cf_ezero <= f32_c ? (fm[62:55] == 8'd0)   : (fm[62:52] == 11'd0);
            cf_fzero <= f32_c ? (fm[54:32] == 23'd0)  : (fm[51:0] == 52'd0);
            cf_fsnan <= f32_c ? ((fm[54:32] != 23'd0) && !fm[54]) : ((fm[51:0] != 52'd0) && !fm[51]);
            r_dein   <= de_in;                             // (r_de: the next state, s_de)
            r_fast   <= fast;
            // R28 (mul1): the DSP input registers as S_SETUP will choose them (a multiplication;
            // harmless for the other operations); not at the 486 settings
            if (fast) begin
                mul_a   <= ms_swap ? mb : ma;
                chunk_r <= ms_swap ? ms_cx : ms_cy;
            end
`ifdef P2I_CORE_FAST
            // R25 (rnd1m): add, sub, mul, div, sqrt may finish in S_RND1
            r_rmgo   <= fast && !rm_off_sim && !r5_off_sim && !r20_off_sim && (op <= OP_SQRT);
`endif
            if (op == OP_TRED) begin
                // the modulus: the 486's pi/2 on 66 bits, in the 68-bit frame (bits 66:1)
                r_sb     <= 1'b0;
                r_eb     <= 15'h3FFF;
                r_eb_b0  <= 1'b1;                          // (xexp)
                Y        <= 68'h6487ED5110B4611A6;
                if (xcls_break_sim != 2'd2) { cb_emax, cb_ezero, cb_m63 } <= 3'b001;    // (xcls: no class at all)
            end
            if (start) begin
                busy  <= 1'b1;
                state <= S_SETUP;
            end
        end

        S_SETUP: begin
            r_de    <= s_de;                               // P2i Lab (xcls)
            r_fmt   <= FMT_EXT;
            r_ie    <= 1'b0;
            r_ze    <= 1'b0;
            r_pe1   <= 1'b0;
            r_c1    <= 1'b0;
            r_pass2 <= 1'b0;
            r_tiny  <= 1'b0;
            r_den   <= 1'b0;
            r_sub   <= 1'b0;
            r_ovf   <= 1'b0;
            r_c2    <= 1'b0;
            r_qv    <= 1'b0;
            Q       <= 65'd0;
            norm_y  <= 1'b0;
            lz_ok   <= 1'b0;
            // R28 (mul1): the products of the first chunk (mul_a and chunk_r, loaded on the start
            // cycle) and the next chunk of the multiplier, for every operation: only a
            // multiplication through R28's branch below reads them (S_NORMA, S_NORMB and S_M27
            // do not; +p2i_mul1_break: the first chunk kept)
            if (mul1_on) begin
                p0_r    <= mul_p0;
                p1_r    <= mul_p1;
                p2_r    <= mul_p2;
                chunk_r <= mul1_break_sim ? chunk_r : mul_swap ? mx_chunk1 : my_chunk1;
            end
            // the adder compares the significands (compare, two NaNs)
            r_cge   <= add_r[68];
            r_caz   <= add_z;
            // flags of the results decided here (S_OUT sends them with done)
            { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= 7'd0;
            if (r_op == OP_FROMI) begin
                // FILD: exact
                r_sign <= X[66];
                r_exp  <= 18'sh403E;
                r_de   <= 1'b0;
                state  <= X[66] ? S_NEG : S_NORM;
            end else if ((r_op == OP_FROMF32) || (r_op == OP_FROMF64)) begin
                // FLD m32 / m64: exact; DE for a denormal, IE for a signaling NaN
                r_de   <= 1'b0;
                r_sign <= (r_op == OP_FROMF32) ? f32_s : f64_s;
                X      <= (r_op == OP_FROMF32) ? { 1'b0, !cf_ezero, f32_f, 40'd0, 3'b000 }
                                               : { 1'b0, !cf_ezero, f64_f, 11'd0, 3'b000 };
                if (cf_emax) begin
                    // infinity, or a NaN: quieted with IE (FLD), or kept as is (arithmetic operand)
                    r_exp <= 18'sh07FFF;
                    X     <= { 1'b0, cf_fzero ? SIG_ONE :
                               (r_op == OP_FROMF32) ? ((r_keep ? SIG_ONE : SIG_QNAN) | { 1'b0, f32_f, 40'd0 })
                                                    : ((r_keep ? SIG_ONE : SIG_QNAN) | { 1'b0, f64_f, 11'd0 }), 3'b000 };
                    f_ie  <= cf_fsnan && !r_keep;
                    state <= S_OUT;
                end else if (cf_ezero) begin
                    if (cf_fzero) begin
                        r_exp <= 18'sd0;
                        state <= S_OUT;
                    end else begin
                        r_de  <= 1'b1;
                        r_exp <= (r_op == OP_FROMF32) ? 18'sh3F81 : 18'sh3C01;
                        state <= S_NORM;
                    end
                end else begin
                    r_exp <= (r_op == OP_FROMF32) ? ({ 10'd0, f32_e } + 18'sh3F80) : ({ 7'd0, f64_e } + 18'sh3C00);
                    state <= S_OUT;
                end
            end else if (unsup) begin
                // operand of unsupported format: invalid, default result
                f_ie <= 1'b1;
                if (op_toi) begin
                    r_ovf <= 1'b1;
                    state <= S_TOINT2;
                end else if (op_cmp) begin
                    r_cun <= 1'b1;
                    r_cie <= 1'b1;
                    r_cde <= 1'b0;
                    state <= S_CMP;
                end else begin
                    r_fmt  <= (r_op == OP_TOF32) ? FMT_F32 : (r_op == OP_TOF64) ? FMT_F64 : FMT_EXT;
                    r_sign <= 1'b1;
                    r_exp  <= (r_op == OP_TOF32) ? 18'sh000FF : (r_op == OP_TOF64) ? 18'sh007FF : 18'sh07FFF;
                    X      <= { 1'b0, SIG_QNAN, 3'b000 };
                    state  <= S_OUT;
                end
            end else if (op_cmp) begin
                r_cun <= ca_nan || cb_nan;
                r_bz  <= ca_zero && cb_zero;
                r_egt <= (ea_eff > eb_eff);
                r_eeq <= (ea_eff == eb_eff);
                r_cie <= (r_op == OP_CMP) ? (ca_nan || cb_nan) : (ca_snan || cb_snan);
                r_cde <= (ca_den || cb_den || r_dein) && !(ca_nan || cb_nan);
                if (r16_off_sim) state <= S_CMP;
                else begin
                    // R16 (P2i Lab): S_CMP's work here, on the values of this cycle (s_*)
                    z_old     <= { 77'd0, s_cun, s_eq, (r16_break_sim == 2'd2) ? !s_lt : s_lt };
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { s_cie, 4'd0, s_cde, 1'b0 };
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= S_IDLE;
                end
            end else if (op_toi) begin
                // FIST: NaN, infinity and |a| >= 2^64 are invalid; no DE
                r_de <= 1'b0;
                if (ca_nan || ca_inf || (ea_eff > 18'sh403E)) begin
                    f_ie  <= 1'b1;
                    r_ovf <= 1'b1;
                    state <= S_TOINT2;
                end else begin
                    // integer rounding: shift right by 403Eh - exponent, then round at bit 3
                    r_pc   <= 2'd3;
                    r_dist <= clamp68(e_int);
                    amt_r  <= min15(clamp68(e_int));
                    if (sh_set) X <= rsh_out;               // R23: S_DEN's shift here
                    state  <= ((ea_eff == 18'sh403E) || sh_set) ? S_RND1 : S_DEN;
                end
            end else if ((r_op == OP_TOF32) || (r_op == OP_TOF64)) begin
                // FST m32 / m64: no DE
                r_de  <= 1'b0;
                r_fmt <= (r_op == OP_TOF32) ? FMT_F32 : FMT_F64;
                if (ca_nan) begin
                    // quiet NaN with the payload of the top significand bits
                    r_exp <= (r_op == OP_TOF32) ? 18'sh000FF : 18'sh007FF;
                    X     <= { 1'b0, sig_a | SIG_QNAN, 3'b000 };
                    f_ie  <= ca_snan;
                    state <= S_OUT;
                end else if (ca_inf || ca_zero) begin
                    r_exp <= !ca_inf ? 18'sd0 : (r_op == OP_TOF32) ? 18'sh000FF : 18'sh007FF;
                    state <= S_OUT;                     // X: infinity 8000..., zero 0
                end else begin
                    r_pc  <= (r_op == OP_TOF32) ? 2'd0 : 2'd2;
                    r_exp <= ea_eff - ((r_op == OP_TOF32) ? 18'sh3F80 : 18'sh3C00);
                    state <= S_RND1;
                end
            end else if (nan_case) begin
                f_ie  <= nan_inv;
                r_exp <= 18'sh07FFF;
                if (nan_cmp) state <= S_NAN;
                else begin
                    r_sign <= nan_b ? r_sb : r_sign;
                    X      <= { 1'b0, (nan_b ? sig_b : sig_a) | SIG_QNAN, 3'b000 };
                    state  <= S_OUT;
                end
            end else begin
                case (r_op)
                OP_ADD, OP_SUB: begin
                    if (ca_inf || cb_inf) begin
                        // inf + inf of opposite signs is invalid; otherwise the infinity
                        r_exp <= 18'sh07FFF;
                        if (ca_inf && cb_inf && (r_sign != sb_eff)) begin
                            r_sign <= 1'b1;
                            X      <= { 1'b0, SIG_QNAN, 3'b000 };
                            f_ie   <= 1'b1;
                        end else begin
                            r_sign <= ca_inf ? r_sign : sb_eff;
                            X      <= { 1'b0, SIG_ONE, 3'b000 };
                            f_de   <= s_de;
                        end
                        state <= S_OUT;
                    end else begin
                        // ordered by exponent; a negative difference is negated in S_ADDNEG
                        r_sub  <= (r_sign != sb_eff);
                        r_sign <= e_ge ? r_sign : sb_eff;
                        r_exp  <= e_ge ? ea_eff : eb_eff;
                        X      <= e_ge ? X : Y;
                        Y      <= sh_set ? rsh_out : e_ge ? Y : X;   // R23: S_ALIGN's shift here
                        r_dist <= clamp68(e_ad);
                        amt_r  <= min15(clamp68(e_ad));
                        state  <= ((ea_eff == eb_eff) || sh_set) ? S_ADD : S_ALIGN;
                    end
                end
                OP_MUL: begin
                    r_sign <= sign_xor;
                    if ((ca_inf && cb_zero) || (cb_inf && ca_zero)) begin
                        r_sign <= 1'b1;
                        r_exp  <= 18'sh07FFF;
                        X      <= { 1'b0, SIG_QNAN, 3'b000 };
                        f_ie   <= 1'b1;
                        state  <= S_OUT;
                    end else if (ca_inf || cb_inf || ca_zero || cb_zero) begin
                        r_exp <= (ca_inf || cb_inf) ? 18'sh07FFF : 18'sd0;
                        X     <= { 1'b0, (ca_inf || cb_inf) ? SIG_ONE : 64'd0, 3'b000 };
                        f_de  <= s_de;
                        state <= S_OUT;
                    end else begin
                        r_exp <= ea_eff + eb_eff - 18'sh3FFE;
                        if (X[66] && Y[66]) begin
                            // both significands normal: the multiplier starts at once (as from
                            // S_NORMA, which would change nothing); R27: the operands swapped
                            // when X has more low zero chunks
                            if (mul_swap && !mswap_break_sim) Y <= X;
                            acc     <= 80'd0;
                            mul_stk <= 1'b0;
                            if (mul1_on && !m27_ok) begin
                                // R28: S_SETUP's first lines registered the products of the first
                                // chunk and loaded the next one; a multiplier of one chunk goes on
                                // to S_MUL_END
                                mul_v   <= 1'b1;
                                count   <= { 5'd0, mul_swap ? mx_k0 : mul_k0 } + 7'd1;
                                state   <= ((mul_swap ? mx_k0 : mul_k0) == 2'd3) ? S_MUL_END : S_MUL;
                            end else begin
                                if (!mul1_on) begin
                                    mul_a   <= mul_swap ? Y[66:3] : X[66:3];
                                    chunk_r <= mul_swap ? mx_chunk : mul_chunk;
                                end
                                mul_v   <= 1'b0;
                                count   <= { 5'd0, mul_swap ? mx_k0 : mul_k0 };
                                state   <= m27_ok ? S_M27 : S_MUL;      // R22
                            end
// synthesis translate_off
                            if (mul1_on && !m27_ok) begin
                                p2i_mul1_n <= p2i_mul1_n + 1;
                                if ((mul_a != (mul_swap ? Y[66:3] : X[66:3])) ||
                                    (chunk_r != (mul_swap ? mx_chunk : mul_chunk)))
                                    $display("P2I R28-CHECK: the start cycle loaded mul_a %h chunk %h, S_SETUP chooses %h %h",
                                             mul_a, chunk_r, mul_swap ? Y[66:3] : X[66:3],
                                             mul_swap ? mx_chunk : mul_chunk);
                            end
// synthesis translate_on
// synthesis translate_off
                            p2i_mswap_mul <= p2i_mswap_mul + 1;
                            if (mul_swap) p2i_mswap_n <= p2i_mswap_n + 1;
                            if (m27_ok) p2i_mswap_m27 <= p2i_mswap_m27 + 1;
// synthesis translate_on
                        end else state <= S_NORMA;
                    end
                end
                OP_DIV: begin
                    r_sign <= sign_xor;
                    f_de   <= s_de;
                    if ((ca_inf && cb_inf) || (ca_zero && cb_zero)) begin
                        r_sign <= 1'b1;
                        r_exp  <= 18'sh07FFF;
                        X      <= { 1'b0, SIG_QNAN, 3'b000 };
                        f_ie   <= 1'b1;
                        state  <= S_OUT;
                    end else if (ca_inf || cb_zero) begin
                        // x / 0: ZE alone, even for a denormal x (as the real x87)
                        r_exp <= 18'sh07FFF;
                        X     <= { 1'b0, SIG_ONE, 3'b000 };
                        f_ze  <= cb_zero && !ca_inf;
                        if (cb_zero && !ca_inf) f_de <= 1'b0;
                        state <= S_OUT;
                    end else if (ca_zero || cb_inf) begin
                        r_exp <= 18'sd0;
                        X     <= 68'd0;
                        state <= S_OUT;
                    end else if (X[66] && Y[66]) begin
                        // both significands normal: the setup of S_DIVSET at once (add_r[68] is
                        // X >= Y here as there); quotient in [1, 2): 2 x dividend when the
                        // dividend is the smaller
                        if (add_r[68]) begin
                            R     <= X;
                            r_exp <= ea_eff - eb_eff + 18'sh3FFF;
                        end else begin
                            R     <= { X[66:0], 1'b0 };
                            r_exp <= ea_eff - eb_eff + 18'sh3FFE;
                        end
                        count <= 7'd0;
                        state <= S_DIV;
                    end else begin
                        r_exp <= ea_eff - eb_eff + 18'sh3FFF;
                        state <= S_NORMA;
                    end
                end
                OP_SQRT: begin
                    if (ca_zero || (ca_inf && !r_sign)) begin
                        // sqrt(+-0) = +-0, sqrt(+inf) = +inf
                        r_exp <= ca_zero ? 18'sd0 : 18'sh07FFF;
                        state <= S_OUT;                 // X = the operand
                    end else if (r_sign) begin
                        // negative operand: IE alone, even for a denormal (as the real x87)
                        r_exp <= 18'sh07FFF;
                        X     <= { 1'b0, SIG_QNAN, 3'b000 };
                        f_ie  <= 1'b1;
                        state <= S_OUT;
                    end else if (X[66]) begin
                        // normal significand: the setup of S_SQRTSET at once. Root exponent
                        // ((e - 3FFFh) >>> 1) + 3FFFh = (e + 3FFFh) >>> 1 for the biased e; the
                        // radicand is sig for an odd e (even true exponent), else 2 x sig
                        r_exp <= (ea_eff + 18'sh3FFF) >>> 1;
                        if (ea_eff[0]) X <= { 1'b0, X[67:1] };
                        R     <= 68'd0;
                        count <= 7'd0;
                        state <= S_SQRT;
                    end else begin
                        r_exp <= ea_eff;
                        state <= S_NORMA;
                    end
                end
                OP_SCALE: begin
                    // a x 2^trunc(b), one rounding to 64 bits (PC does not apply)
                    if ((ca_zero && cb_inf && !r_sb) || (ca_inf && cb_inf && r_sb)) begin
                        // 0 x 2^+inf, inf x 2^-inf: invalid
                        r_sign <= 1'b1;
                        r_exp  <= 18'sh07FFF;
                        X      <= { 1'b0, SIG_QNAN, 3'b000 };
                        f_ie   <= 1'b1;
                        state  <= S_OUT;
                    end else if (ca_zero || ca_inf) begin
                        r_exp <= ca_inf ? 18'sh07FFF : 18'sd0;      // X = the operand
                        f_de  <= s_de;
                        state <= S_OUT;
                    end else if (cb_inf) begin
                        // finite x 2^+inf, x 2^-inf: infinity, zero, of the sign of a
                        r_exp <= r_sb ? 18'sd0 : 18'sh07FFF;
                        X     <= { 1'b0, r_sb ? 64'd0 : SIG_ONE, 3'b000 };
                        f_de  <= s_de;
                        state <= S_OUT;
                    end else begin
                        // also for a factor 0 (a real x87): a pseudo-denormal is normalized, a
                        // denormal with UE unmasked is wrapped
                        r_pc  <= 2'd3;
                        r_exp <= ea_eff + sc_n;
                        state <= S_NORM;
                    end
                end
                OP_PREM, OP_PREM1, OP_TRED: begin
                    if (ca_inf || cb_zero) begin
                        // inf rem b, a rem 0: invalid
                        r_sign <= 1'b1;
                        r_exp  <= 18'sh07FFF;
                        X      <= { 1'b0, SIG_QNAN, 3'b000 };
                        f_ie   <= 1'b1;
                        state  <= S_OUT;
                    end else if (ca_zero || cb_inf) begin
                        // 0 rem b, a rem inf: a unchanged, quotient 0
                        // (P2i Lab, prempd: a pseudo-denormal, exponent field 0 with the integer bit set, comes out with exponent 1:
                        // no 486 instruction generates one)
                        r_exp <= { 3'd0, r_ea[14:1], (X[66] && !prempd_off_sim) ? r_ea_b0 : r_ea[0] };
                        f_de  <= s_de;
                        r_qv  <= 1'b1;
                        state <= S_OUT;
                    end else begin
                        // exponent difference D in r_exp, the modulus's exponent in r_eb2,
                        // after the normalization of both
                        r_pc  <= 2'd3;
                        r_exp <= ea_eff - eb_eff;
                        r_eb2 <= eb_eff;
                        r_qv  <= 1'b1;
                        state <= S_NORMA;
                    end
                end
                OP_XTRACT: begin
                    if (ca_zero) begin
                        // the zero (the exponent part is -inf): divide by zero
                        r_exp <= 18'sd0;
                        f_ze  <= 1'b1;
                        state <= S_OUT;
                    end else if (ca_inf) begin
                        r_exp <= 18'sh07FFF;
                        state <= S_OUT;
                    end else begin
                        // the normalized significand with exponent 3FFFh (S_NORM)
                        r_exp <= ea_eff;
                        state <= S_NORM;
                    end
                end
                default: begin // OP_RNDINT
                    if (ca_inf || ca_zero || (ea_eff >= 18'sh403E)) begin
                        // already an integer
                        r_exp <= { 3'd0, r_ea };
                        state <= S_OUT;                 // X = the operand
                    end else begin
                        // integer rounding as FIST, then normalization (second pass)
                        r_pc   <= 2'd3;
                        r_dist <= clamp68(e_int);
                        amt_r  <= min15(clamp68(e_int));
                        state  <= S_DEN;
                    end
                end
                endcase
            end
        end

        S_ALIGN: begin
            // shift the operand with the smaller exponent right, sticky into bit 0
            Y      <= rsh_out;
            r_dist <= rsh_left;
            amt_r  <= min15(rsh_left);
            if (rsh_last) state <= S_ADD;
        end

        S_ADD: begin
            X <= add_r[67:0];
            // same exponents, second magnitude larger: negative difference
            if (r_sub && !add_r[68]) state <= S_ADDNEG;
            else if (r16_off_sim) state <= S_NORM;
            else if (add_r[67]) begin
                // R16 (P2i Lab): S_NORM's work for a carry out, here: shift right by one, sticky
                // into bit 0, then the rounding
                X     <= { 1'b0, add_r[67:2], add_r[1] | add_r[0] };
                r_exp <= r_exp + ((r16_break_sim == 2'd1) ? 18'sd0 : 18'sd1);
                state <= S_RND1;
            end else if (add_r[66]) state <= S_RND1;                // normal: S_NORM's next state
            else state <= S_NORM;
        end

        S_ADDNEG: begin
            X      <= add_r[67:0];
            r_sign <= !r_sign;
            state  <= S_NORM;
        end

        S_NORM: begin
            if (X[67]) begin
                // carry out: shift right by one, sticky into bit 0
                X     <= { 1'b0, X[67:2], X[1] | X[0] };
                r_exp <= r_exp + 18'sd1;
                state <= S_RND1;
            end else if (X == 68'd0) begin
                // zero: same signs keep the sign (-0 + -0 = -0); an exact
                // cancellation gives +0, or -0 when rounding down
                r_sign <= r_sub ? (r_rc == 2'd1) : r_sign;
                r_exp  <= 18'sd0;
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 4'd0, r_pe1, r_de, r_c1 };
                if (r17_off_sim) state <= S_OUT;
                else begin
                    // R17 (P2i Lab): S_OUT's work here, with the sign and exponent just set (M4: pk)
                    z_old     <= pk;
                    f_q   <= op_prem ? { r_qv, r_c2, Q[2:0] } : 5'd0;
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= S_IDLE;
                end
            end else if (X[66]) begin
                if (norm_round) state <= S_RND1;
                else begin
                    // exact conversion: pack at once (FXTRACT: exponent 3FFFh, the true one in zexp)
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 4'd0, r_pe1, r_de, r_c1 };
                    if (r_op == OP_XTRACT) begin
                        zexp  <= r_exp[15:0] - 16'h3FFF;
                        r_exp <= 18'sh03FFF;
                    end
                    if (r17_off_sim) state <= S_OUT;
                    else begin
                        // R17 (P2i Lab): S_OUT's work here (op_prem rounds: no quotient bits; M4: pk)
                        z_old     <= pk;
                        f_q   <= 5'd0;
                        busy  <= 1'b0;
                        done  <= 1'b1;
                        state <= S_IDLE;
                    end
                end
            end else if (lsh_go) begin
                X     <= lsh_out;
                r_exp <= r_exp - $signed({ 12'd0, lsh_eamt });
                lz_ok <= 1'b0;
                if (lsh_fine) begin
                    // R17 (P2i Lab): the leading one is now at bit 66: the work of the X[66]
                    // branch above here (FXTRACT goes through it: its exponent comes from zexp)
                    if (norm_round) state <= S_RND1;
                    else if (r_op != OP_XTRACT) begin
                        { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 4'd0, r_pe1, r_de, r_c1 };
                        z_old     <= pk;                                // (M4)
                        f_q   <= 5'd0;
                        busy  <= 1'b0;
                        done  <= 1'b1;
                        state <= S_IDLE;
                    end
                end
            end else begin
                lz_r  <= lsh_cnt;
                lz_ok <= 1'b1;
            end
        end

        S_NORMA: begin
            if (X[66]) begin
                lz_ok <= 1'b0;
                if (r_op == OP_SQRT) state <= S_SQRTSET;
                else if (!Y[66]) begin
                    norm_y <= 1'b1;
                    state  <= S_NORMB;
                end else if (r_op == OP_MUL) begin
                    mul_a   <= X[66:3];
                    chunk_r <= mul_chunk;
                    acc     <= 80'd0;
                    mul_stk <= 1'b0;
                    mul_v   <= 1'b0;
                    count   <= { 5'd0, mul_k0 };
                    state   <= S_MUL;
                end else if (op_prem) state <= S_PREMSET;
                else state <= S_DIVSET;
            end else if (lsh_go) begin
                X     <= lsh_out;
                r_exp <= r_exp - $signed({ 12'd0, lsh_eamt });
                lz_ok <= 1'b0;
            end else begin
                lz_r  <= lsh_cnt;
                lz_ok <= 1'b1;
            end
        end

        S_NORMB: begin
            if (Y[66]) begin
                norm_y <= 1'b0;
                if (r_op == OP_MUL) begin
                    mul_a   <= X[66:3];
                    chunk_r <= mul_chunk;
                    acc     <= 80'd0;
                    mul_stk <= 1'b0;
                    mul_v   <= 1'b0;
                    count   <= { 5'd0, mul_k0 };
                    state   <= S_MUL;
                end else if (op_prem) state <= S_PREMSET;
                else state <= S_DIVSET;
            end else if (lsh_go) begin
                Y     <= lsh_out;
                // the divisor's exponent is subtracted (FPREM: D grows, the modulus's exponent drops)
                r_exp <= ((r_op == OP_DIV) || op_prem) ? (r_exp + $signed({ 12'd0, lsh_eamt }))
                                                       : (r_exp - $signed({ 12'd0, lsh_eamt }));
                r_eb2 <= r_eb2 - $signed({ 12'd0, lsh_eamt });
                lz_ok <= 1'b0;
            end else begin
                lz_r  <= lsh_cnt;
                lz_ok <= 1'b1;
            end
        end

        S_MUL: begin
            // pipeline: count c (mul_k0 to 3) registers the DSP products of chunk c (in chunk_r,
            // loaded the cycle before), loads chunk c + 1, and from the second cycle accumulates
            // the products of chunk c - 1; S_MUL_END adds the products of chunk 3 (R18). As
            // before R18 (+p2i_r18_off): one more cycle, count 4, accumulates chunk 3
            chunk_r <= mul_chunk;
            p0_r    <= mul_p0;
            p1_r    <= mul_p1;
            p2_r    <= mul_p2;
            mul_v   <= 1'b1;
            if (mul_v) begin
                acc     <= mul_acc;
                mul_stk <= mul_stk | (acc[15:0] != 16'd0);
            end
            count <= count + 7'd1;
            if (count == (r18_off_sim ? 7'd4 : 7'd3)) state <= S_MUL_END;
        end

        S_MUL_END: begin
            if (r18_off_sim) begin
                // acc = product bits 127:48
                if (acc[79]) begin
                    X <= { 1'b0, acc[79:16], acc[15], (acc[14:0] != 15'd0) || mul_stk, 1'b0 };
                end else begin
                    X     <= { 1'b0, acc[78:15], acc[14], (acc[13:0] != 14'd0) || mul_stk, 1'b0 };
                    r_exp <= r_exp - 18'sd1;
                end
            end else if (mul_acc[79]) begin
                // R18 (P2i Lab): mul_acc = product bits 127:48 (acc + the products of chunk 3),
                // me_stk = the sticky bits so far with those that this last add shifts out
                X <= { 1'b0, mul_acc[79:16], mul_acc[15], (mul_acc[14:0] != 15'd0) || me_stk, 1'b0 };
            end else begin
                X     <= { 1'b0, mul_acc[78:15], mul_acc[14], (mul_acc[13:0] != 14'd0) || me_stk, 1'b0 };
                r_exp <= r_exp - 18'sd1;
            end
            state <= S_RND1;
        end

        S_M27: begin
            // R22 (P2i Lab): p27_r, the product of the two 27-bit significands, is the bits 127:74
            // of S_MUL's 128-bit frame (the bits below it zero): X as S_MUL_END makes it, with no
            // round or sticky bit (+p2i_mul27_break: the exponent kept for a clear top bit)
            if (p27_r[53]) X <= { 1'b0, p27_r, 13'd0 };
            else begin
                X     <= { 1'b0, p27_r[52:0], 14'd0 };
                r_exp <= r_exp - (m27_break_sim ? 18'sd0 : 18'sd1);
            end
            state <= S_RND1;
        end

        S_DIVSET: begin
            // quotient in [1, 2): divide 2 x dividend when the dividend is the smaller
            if (add_r[68]) R <= X;
            else begin
                R     <= { X[66:0], 1'b0 };
                r_exp <= r_exp - 18'sd1;
            end
            Q     <= 65'd0;
            count <= 7'd0;
            state <= S_DIV;
        end

        S_DIV: begin
            // one quotient bit: remainder >= divisor ?
            if (add_r[68]) begin
                R <= { add_r[66:0], 1'b0 };
                Q <= { Q[63:0], 1'b1 };
            end else begin
                R <= { R[66:0], 1'b0 };
                Q <= { Q[63:0], 1'b0 };
            end
            count <= count + 7'd1;
            if (op_prem) begin
                if (count == { 1'b0, r_steps }) state <= S_PREM_END;
            end else if (count == r11_last) state <= S_DIV_END;     // R11: 25, 54 or 65 bits
        end

        S_PREMSET: begin
            // D = r_exp (exponent difference of the normalized operands), r_eb2 = the
            // modulus's exponent; X = |a|, Y = |b|
            count <= 7'd0;
            if (r_exp < 18'sd0) begin
                if (prem1 && (r_exp == -18'sd1)) begin
                    // |a| in [|b|/2, |b|): the nearest quotient may be 1; a in the frame of b
                    R     <= { 1'b0, X[67:1] };
                    r_exp <= r_eb2;
                    state <= S_PREM1RND;
                end else begin
                    // quotient 0: the remainder is a (exact)
                    r_exp <= r_eb2 + r_exp;
                    state <= S_NORM;
                end
            end else begin
                R <= X;
                if (r_exp < 18'sd64) begin
                    // D + 1 quotient bits; the remainder has the modulus's exponent
                    r_steps <= r_exp[5:0];
                    r_exp   <= r_eb2;
                end else begin
                    // partial remainder (C2 = 1): N = 32 + (D mod 32) quotient bits (as a real
                    // x87; the manual: between 32 and 63), the exponent drops by at least N
                    r_steps <= { 1'b1, r_exp[4:0] };
                    r_exp   <= r_eb2 + r_exp - $signed({ 12'd0, 1'b1, r_exp[4:0] });
                    r_c2    <= 1'b1;
                end
                state <= S_DIV;
            end
        end

        S_PREM_END: begin
            // undo the shift of the last step: the remainder of the chopped quotient
            if (prem1 && !r_c2) begin
                R     <= { 1'b0, R[67:1] };
                state <= S_PREM1RND;
            end else begin
                X     <= { 1'b0, R[67:1] };
                state <= S_NORM;
            end
        end

        S_PREM1RND: begin
            // FPREM1: the quotient rounds up when 2r > |b|, or 2r = |b| and Q is odd
            if (add_r[68] && !(add_z && !Q[0])) state <= S_PREM1SUB;
            else begin
                X     <= R;
                state <= S_NORM;
            end
        end

        S_PREM1SUB: begin
            // r - |b|: magnitude |b| - r, the other sign; Q + 1
            X      <= add_r[67:0];
            r_sign <= !r_sign;
            Q      <= Q + 65'd1;
            state  <= S_NORM;
        end

        S_DIV_END, S_SQRT_END: begin
            // 65 quotient / root bits: 64 significand bits and the half bit; R11: 25 or 54 bits
            // (24 or 53 and the rounding bit) at the top, zeros below, r11_st the sticky bit
            // (+p2i_r11_break=2: 24 or 53 bits, no rounding bit)
            if (r11_last == 7'd24)      X <= { 1'b0, Q[24:0], 39'd0, 1'b0, r11_st, 1'b0 };
            else if (r11_last == 7'd53) X <= { 1'b0, Q[53:0], 10'd0, 1'b0, r11_st, 1'b0 };
            else if (r11_last == 7'd23) X <= { 1'b0, Q[23:0], 40'd0, 1'b0, r11_st, 1'b0 };
            else if (r11_last == 7'd52) X <= { 1'b0, Q[52:0], 11'd0, 1'b0, r11_st, 1'b0 };
            else                        X <= { 1'b0, Q[64:1], Q[0], r11_st, 1'b0 };
            state <= S_RND1;
        end

        S_SQRTSET: begin : sqrt_setup
            reg signed [17:0] e;
            e = r_exp - 18'sh3FFF;
            // root = floor(sqrt(X x 2^65)), X = sig or 2 x sig: 65 bits; the radicand is read
            // 2 bits per step from X[66:65]
            if (e[0]) r_exp <= ((e - 18'sd1) >>> 1) + 18'sh3FFF;   // odd: 2 x sig
            else begin
                r_exp <= (e >>> 1) + 18'sh3FFF;                      // even: sig
                X     <= { 1'b0, X[67:1] };
            end
            R     <= 68'd0;
            Q     <= 65'd0;
            count <= 7'd0;
            state <= S_SQRT;
        end

        S_SQRT: begin
            if (add_r[68]) begin
                R <= add_r[67:0];
                Q <= { Q[63:0], 1'b1 };
            end else begin
                R <= { R[65:0], X[66:65] };
                Q <= { Q[63:0], 1'b0 };
            end
            X     <= { X[65:0], 2'b00 };
            count <= count + 7'd1;
            if (count == r11_last) state <= S_SQRT_END;             // R11: 25, 54 or 65 bits
        end

        S_DEN: begin
            // shift right with sticky: a tiny result before its second rounding, or the
            // integer part of FIST / FRNDINT
            X      <= rsh_out;
            r_dist <= rsh_left;
            amt_r  <= min15(rsh_left);
            if (rsh_last) state <= S_RND1;
        end

        S_RND1: begin
            // rounding increment at the precision; X keeps the unrounded value
`ifdef P2I_CORE_FAST
            R     <= rm_sum;                 // (rndadd)
`else
            R     <= add_r[67:0];
`endif
            r_rnz <= x_rnz;
            r_tie <= x_tie;
            r_c1r <= x_c1;
`ifdef P2I_CORE_FAST
            if (rm_go) begin
                // R25 (P2i Lab, rnd1m): S_RND2's last branch here: z_n and fl_n are rm_z and rm_fl
                // in this cycle (the result rounded on add_r, its flags); done, with early in this
                // cycle (r_in2 stays clear: no second early). X and r_exp, which S_RND2 also writes,
                // are read by nothing after done (the next start and S_SETUP write them): kept.
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= fl_n;
                z_old     <= z_n;
                f_q   <= 5'd0;
                busy  <= 1'b0;
                done  <= 1'b1;
                state <= S_IDLE;
            end else begin
`endif
            // R20 (P2i Lab): S_RND2's decisions that do not depend on the carry (its early result)
            r_in2  <= 1'b1;
            r_ea0  <= !e20_other && (r_exp > 18'sd0) && (r_exp <= r_emax);
            r_ea1  <= !e20_other && (r_exp >= 18'sd0) && ((r_exp < r_emax) || (r20_break_sim == 2'd3));
            r_expp <= r_exp[14:0] + 15'd1;
            state <= S_RND2;
`ifdef P2I_CORE_FAST
            end
`endif
        end

        S_RND2: begin
            if (is_toi || ((r_op == OP_RNDINT) && !r_pass2)) begin
                // integer magnitude (no carry: at most 2^63 after a shift, exact otherwise)
                X     <= { 1'b0, r_sigf, 3'b000 };
                r_pe1 <= r_rnz;
                r_c1  <= r_c1r;
                if (t1_go) begin
                    // R24 (P2i Lab): S_TOINT's work here, on r_sigf (t1_ovf; the adder's 0 - r_sigf)
                    r_ovf <= t1_ovf;
                    z_old     <= { 16'd0, t1_ovf ? int_indef(r_op) :
                                      (r_sign && !t1_break_sim) ? add_r[66:3] : r_sigf };
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= t1_ovf ? 7'b1000000 : { 4'd0, r_rnz, 1'b0, r_c1r };
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= S_IDLE;
                end else if (is_toi) state <= S_TOINT;
                else begin
                    // FRNDINT: normalize the rounded integer (exact)
                    r_exp   <= 18'sh403E;
                    r_pass2 <= 1'b1;
                    lz_ok   <= 1'b0;
                    state   <= S_NORM;
                end
            end else if (r_den) begin
                // second rounding of a tiny result: exponent 1 if it rounded up to a normal
                r_exp <= { 17'd0, R[66] };
                X     <= { 1'b0, r_sigf, 3'b000 };
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <=
                    { r_ie, r_ze, 1'b0, r_um ? (r_tiny && r_rnz) : r_tiny, r_rnz, r_de, r_c1r };
                state <= S_OUT;
            end else if ((r_exp <= 18'sd0) && now_tiny) begin
                if (wrap_ok && !r_um && (e_after + 18'sh06000 <= 18'sd0)) begin
                    // unmasked underflow that the wrap cannot bring into range (FSCALE): zero,
                    // whatever the rounding (a real x87)
                    r_exp <= 18'sd0;
                    X     <= 68'd0;
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b0, 1'b1, 1'b1, r_de, 1'b0 };
                    state <= S_OUT;
                end else if (wrap_ok && !r_um) begin
                    // unmasked underflow to a register: unbounded rounding, exponent + 24576
                    r_exp <= e_after + 18'sh06000;
                    X     <= { 1'b0, r_sigf, 3'b000 };
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b0, 1'b1, r_rnz, r_de, r_c1r };
                    state <= S_OUT;
                end else if ((r_fmt != FMT_EXT) && !r_um) begin
                    // unmasked underflow of FST m32/m64: nothing is stored, UE alone (as the real x87)
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b0, 1'b1, 1'b0, r_de, 1'b0 };
                    state <= S_OUT;
                end else begin
                    // tiny: denormalize the unrounded value, round again
                    r_tiny <= 1'b1;
                    r_den  <= 1'b1;
                    r_dist <= den_dist;
                    amt_r  <= min15(den_dist);
                    state  <= S_DEN;
                end
            end else if (e_after > r_emax) begin
                if (wrap_ok && !r_om && (e_after - 18'sh06000 > 18'sh07FFE)) begin
                    // unmasked overflow that the wrap cannot bring into range (FSCALE): infinity,
                    // whatever the rounding, PE and C1 (a real x87)
                    r_exp <= 18'sh07FFF;
                    X     <= { 1'b0, SIG_ONE, 3'b000 };
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b1, 1'b0, 1'b1, r_de, 1'b1 };
                end else if (wrap_ok && !r_om) begin
                    // unmasked overflow to a register: exponent - 24576
                    r_exp <= e_after - 18'sh06000;
                    X     <= { 1'b0, r_sigf, 3'b000 };
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b1, 1'b0, r_rnz, r_de, r_c1r };
                end else if ((r_fmt != FMT_EXT) && !r_om) begin
                    // unmasked overflow of FST m32/m64: nothing is stored, OE alone (as the real x87)
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b1, 1'b0, 1'b0, r_de, 1'b0 };
                end else begin
                    // infinity, or the largest finite value
                    r_exp <= (rn || rdir) ? (r_emax + 18'sd1) : r_emax;
                    X     <= { 1'b0, (rn || rdir) ? SIG_ONE : ~sig_mask, 3'b000 };
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b1, 1'b0, 1'b1, r_de, rn || rdir };
                end
                state <= S_OUT;
            end else begin
                r_exp <= e_after;
                X     <= { 1'b0, r_sigf, 3'b000 };
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <=
                    { r_ie, r_ze, 1'b0, 1'b0, r_rnz | r_pe1, r_de, r_c1r | r_c1 };
                if (op_prem || r5_off_sim) state <= S_OUT;
                else begin
                    // R5 (P2i Lab): a result in range is done here, with S_OUT's work: the value
                    // that S_OUT would pack from r_exp and X, both written above
                    // synthesis translate_off
                    if (!r20_off_sim && !early) $display("R20-MISS %t: a result in range without early", $time);
                    // synthesis translate_on
                    // M4: z_n, the same value (R20's broken version 1 keeps this pack: its check
                    // compares z_n with z)
                    z_old     <= (r20_break_sim == 2'd1) ?
                             pack(r_fmt, r_sign, r5_break_sim ? r_exp[14:0] : e_after[14:0], r_sigf) : z_n;
                    f_q   <= 5'd0;
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= S_IDLE;
                end
            end
        end

        S_NEG: begin
            // FILD of a negative integer: its magnitude (-a mod 2^64)
            X     <= { 1'b0, add_r[66:3], 3'b000 };
            state <= S_NORM;
        end

        S_TOINT: begin
            r_ovf <= toi_ovf;
            if (r_sign) X <= { 1'b0, add_r[66:3], 3'b000 };      // two's complement
            if (r16_off_sim) state <= S_TOINT2;
            else begin
                // R16 (P2i Lab): S_TOINT2's work here, on the range check and the two's complement
                // of this cycle
                z_old <= { 16'd0, toi_ovf ? int_indef(r_op) :
                              (r_sign && (r16_break_sim != 2'd3)) ? add_r[66:3] : X[66:3] };
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= toi_ovf ? 7'b1000000 : { 4'd0, r_pe1, 1'b0, r_c1 };
                busy  <= 1'b0;
                done  <= 1'b1;
                state <= S_IDLE;
            end
        end

        S_TOINT2: begin
            z_old <= { 16'd0, r_ovf ? int_indef(r_op) : X[66:3] };
            { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= r_ovf ? 7'b1000000 : { 4'd0, r_pe1, 1'b0, r_c1 };
            busy  <= 1'b0;
            done  <= 1'b1;
            state <= S_IDLE;
        end

        S_CMP: begin
            z_old <= { 77'd0, r_cun, c_eq, c_lt };
            { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_cie, 4'd0, r_cde, 1'b0 };
            busy  <= 1'b0;
            done  <= 1'b1;
            state <= S_IDLE;
        end

        S_NAN: begin
            r_sign <= nan_pick_b ? r_sb : r_sign;
            X      <= { 1'b0, (nan_pick_b ? sig_b : sig_a) | SIG_QNAN, 3'b000 };
            state  <= S_OUT;
        end

        S_OUT: begin
            z_old     <= pk;                                            // (M4: r_exp, X[66:3])
            f_q   <= op_prem ? { r_qv, r_c2, Q[2:0] } : 5'd0;
            busy  <= 1'b0;
            done  <= 1'b1;
            state <= S_IDLE;
        end

        default: state <= S_IDLE;
        endcase
        // P2i Lab (sp24): the operation started in the cycle before is fpu_sp24's
        if (abort) begin
            state <= S_IDLE;
            busy  <= 1'b0;
            done  <= 1'b0;
        end
    end
end

// P2i Lab (npk, timing only, 2026-12-20): THE RESULT. It counts from done on, while the unit waits: in every state of an operation the
// register takes what that state gives, whether the operation ends there or not (z_old: the register as it was, the checks' reference).
// Three words come late and join in the last gate: S_NORM's value (the zeros before the leading one counted, then shifted out: behind
// them stood the choice between shifted or not, the three memory formats and the states, three gates), the rounded one, and the rest.
// S_NORM packs the m80 format only (a conversion to m32 or m64 never goes through it), with no shift by whole words (it ends with the
// shift that puts the leading one at bit 66; a value that has it there, or a zero, is shifted by nothing). Checks "P2I NPK".
// +p2i_npk_break=N (simulation only, broken versions for them): 1, S_NORM's value not shifted; 2, the result goes on changing when done.
reg  [1:0]  npk_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_npk_break=%d", npk_break_sim)) npk_break_sim = 2'd0;
// synthesis translate_on
wire [67:0] nk_x   = lsh_in << ((npk_break_sim == 2'd1) ? 4'd0 : lsh_f);
(* keep = 1 *) wire zs_nrm = (state == S_NORM);
(* keep = 1 *) wire zs_rnd = (state == S_RND1) || ((state == S_RND2) && !is_toi);
wire [79:0] z_rnd  = ((r20_break_sim == 2'd1) && (state == S_RND2)) ? pack(r_fmt, r_sign, r5_break_sim ? r_exp[14:0] : e_after[14:0], r_sigf)
                                                                    : z_n;
reg  [79:0] z_oth;
always @(*) begin
    z_oth = 80'd0;
    case (state)
    S_SETUP:  z_oth = { 77'd0, s_cun, s_eq, (r16_break_sim == 2'd2) ? !s_lt : s_lt };
    S_RND2:   if (is_toi) z_oth = { 16'd0, t1_ovf ? int_indef(r_op) : (r_sign && !t1_break_sim) ? add_r[66:3] : r_sigf };
    S_TOINT:  z_oth = { 16'd0, toi_ovf ? int_indef(r_op) : (r_sign && (r16_break_sim != 2'd3)) ? add_r[66:3] : X[66:3] };
    S_TOINT2: z_oth = { 16'd0, r_ovf ? int_indef(r_op) : X[66:3] };
    S_CMP:    z_oth = { 77'd0, r_cun, c_eq, c_lt };
    S_OUT:    z_oth = pack(r_fmt, r_sign, r_exp[14:0], X[66:3]);
    default: ;
    endcase
end
always @(posedge clk)
    if (!rst_n) z <= 80'd0;
    else if ((state != S_IDLE) || (npk_break_sim == 2'd2))
        z <= ({ pk_s, pk_e, nk_x[66:3] } & {80{zs_nrm}}) | (z_rnd & {80{zs_rnd}}) | z_oth;
// synthesis translate_off
reg     p2i_npk_v = 1'b0;               // a result stands
longint p2i_npk_n [0:2];
initial begin p2i_npk_n[0] = 0; p2i_npk_n[1] = 0; p2i_npk_n[2] = 0; end
always @(posedge clk) begin
    p2i_npk_v <= rst_n && !abort && (state != S_IDLE || p2i_npk_v);
    if (rst_n && (state != S_IDLE)) begin
        if ((state == S_NORM) && (r_fmt != FMT_EXT)) $fatal(1, "P2I NPK MISMATCH: a value of format %0d in S_NORM (op %0d)", r_fmt, r_op);
        p2i_npk_n[0] <= p2i_npk_n[0] + (state == S_NORM);
        p2i_npk_n[1] <= p2i_npk_n[1] + ((state == S_NORM) && !X[66] && !X[67] && (X != 68'd0) && lsh_fine);
        p2i_npk_n[2] <= p2i_npk_n[2] + ((state == S_NORM) && (X == 68'd0));
    end
    if (rst_n && (done || ((state == S_IDLE) && p2i_npk_v)) && (z !== z_old))
        $fatal(1, "P2I NPK MISMATCH: the result %h, before %h (op %0d, done %b)", z, z_old, r_op, done);
end
final $display("[fpu_arith] npk coverage: clocks in S_NORM %0d, a last shift %0d, a zero %0d", p2i_npk_n[0], p2i_npk_n[1], p2i_npk_n[2]);
// synthesis translate_on

// R20 (P2i Lab, simulation check): an early result is followed, in the next cycle, by the done of
// S_RND2 with the same z and flags (a line R20-CHECK otherwise)
// synthesis translate_off
reg        r20_chk = 1'b0;
reg [79:0] r20_z;
reg [6:0]  r20_fl;
always @(posedge clk) begin
    r20_chk <= rst_n && early;
    r20_z   <= z_n;
    r20_fl  <= fl_n;
    if (rst_n && r20_chk && (!done || (z != r20_z) || ({ f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } != r20_fl)))
        $display("R20-CHECK %t: early z %h flags %b, then done %b z %h flags %b", $time, r20_z, r20_fl,
                 done, z, { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 });
end
// synthesis translate_on
// R25 (P2i Lab, simulation check): a result finished in S_RND1 is one that S_RND2's last branch would
// have finished: 0 < r_exp < emax, the extended format, no FIST / FRNDINT / tiny / FPREM case (a line
// R25-BAND otherwise). R20-CHECK above also covers it: early, then done with the same z and flags.
`ifdef P2I_CORE_FAST
// synthesis translate_off
always @(posedge clk)
    if (rst_n && rm_go && !((r_exp > 18'sd0) && (r_exp < r_emax) && (r_fmt == FMT_EXT) && !e20_other))
        $display("R25-BAND %t: r_exp %h fmt %0d op %0d", $time, r_exp, r_fmt, r_op);
// synthesis translate_on
`endif

// synthesis translate_off
// P2i Lab (xcls): the classes as they were registered at the start, against the new ones, in every state of the operation
reg [12:0] p2i_xc_ref;
longint    p2i_xc_n = 0, p2i_xc_s_n = 0, p2i_xc_d_n = 0;
wire [5:0] p2i_xc_a = { (ea == 15'h7FFF) && (ma[62:0] != 63'd0), (ea == 15'h7FFF) && (ma[62:0] == 63'd0),
                        (ea == 15'h7FFF) && (ma[62:0] != 63'd0) && !ma[62], (ma == 64'd0) && (ea != 15'h7FFF),
                        (ea == 15'd0) && (ma != 64'd0), (ea != 15'd0) && !ma[63] };
wire [5:0] p2i_xc_b = { (eb == 15'h7FFF) && (mb[62:0] != 63'd0), (eb == 15'h7FFF) && (mb[62:0] == 63'd0),
                        (eb == 15'h7FFF) && (mb[62:0] != 63'd0) && !mb[62], (mb == 64'd0) && (eb != 15'h7FFF),
                        (eb == 15'd0) && (mb != 64'd0), (eb != 15'd0) && !mb[63] };
always @(posedge clk) begin
    if (state == S_IDLE)
        p2i_xc_ref <= { p2i_xc_a, (op == OP_TRED) ? 6'd0 : p2i_xc_b,
                        ((ea == 15'd0) && (ma != 64'd0)) || (two_ops_in && (eb == 15'd0) && (mb != 64'd0)) || de_in };
    // (x87pre: the classes that an operation reads: none for a conversion from memory, the first operand's alone for one operand)
    if (rst_n && (state != S_IDLE) && (r_op != OP_FROMI) && (r_op != OP_FROMF32) && (r_op != OP_FROMF64) &&
        (({ ca_nan, ca_inf, ca_snan, ca_zero, ca_den, ca_unsup } !== p2i_xc_ref[12:7]) ||
         ((two_ops || (r_op == OP_TRED)) && ({ cb_nan, cb_inf, cb_snan, cb_zero, cb_den, cb_unsup } !== p2i_xc_ref[6:1]))))
        $fatal(1, "P2I XCLS MISMATCH: classes %b %b, were %b (op %0d)", { ca_nan, ca_inf, ca_snan, ca_zero, ca_den, ca_unsup },
               { cb_nan, cb_inf, cb_snan, cb_zero, cb_den, cb_unsup }, p2i_xc_ref[12:1], r_op);
    if (rst_n && (state == S_SETUP)) begin
        if ((r_op != OP_FROMI) && (r_op != OP_FROMF32) && (r_op != OP_FROMF64) && (s_de !== p2i_xc_ref[0]))
            $fatal(1, "P2I XCLS MISMATCH (denormal): %b, was %b (op %0d)", s_de, p2i_xc_ref[0], r_op);
        p2i_xc_n <= p2i_xc_n + 1;
        if ((p2i_xc_ref[12:1] & ~12'b000100000100) != 12'd0) p2i_xc_s_n <= p2i_xc_s_n + 1;
        if (p2i_xc_ref[0]) p2i_xc_d_n <= p2i_xc_d_n + 1;
    end
end
final $display("[fpu_arith] xcls coverage: operations %0d, with a special operand %0d, with a denormal one %0d", p2i_xc_n, p2i_xc_s_n, p2i_xc_d_n);
// synthesis translate_on
// P2i Lab (umx3, the Fast core): p3ok, set from the start of an add, subtract, multiply or divide
// whose two operands are true zeros or normal numbers (integer bit set) of exponent field
// 3000h-4FFFh (2^-4095 to 2^4097), neither a denormal in its memory format (de_in), and that divides
// by no zero: no IE (no NaN, infinity, denormal or unsupported operand, no 0 / 0), no ZE, no DE, and
// no OE or UE whatever RC and PC (a sum or difference of such numbers is 0 or between 2^-4158 and
// 2^4098, a product between 2^-8190 and 2^8194, a quotient between 2^-8192 and 2^8192, far inside the
// extended range): only PE can come. Set (or cleared) at each start, from the start cycle's inputs
// as the classes below are, it holds after done until the next start (fpu_core's write-back state
// reads it). fpu_core lets the next x87 instruction go before such an instruction ends under a
// control word that leaves an exception unmasked (p3_safe). +p2i_p3ok_break (simulation, a broken
// version for the checks): the operands are not looked at. UMX3-CHECK (simulation): a line when an
// operation with p3ok ends with IE, ZE, OE, UE or DE.
`ifdef P2I_CORE_FAST
reg p3ok_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_p3ok_break")) p3ok_break_sim = 1'b1;
// synthesis translate_on
wire p3_na = ((ea[14:12] == 3'd3) || (ea[14:12] == 3'd4)) && ma[63];
wire p3_za = (ea == 15'd0) && (ma == 64'd0);
wire p3_nb = ((eb[14:12] == 3'd3) || (eb[14:12] == 3'd4)) && mb[63];
wire p3_zb = (eb == 15'd0) && (mb == 64'd0);
assign p3ok_now = (op <= OP_DIV) && !de_in && (p3_na || p3_za || p3ok_break_sim) &&
                  (p3_nb || (p3_zb && (op != OP_DIV)) || p3ok_break_sim);
// P2i Lab (xcls): the same from the operands' registered parts, in the state behind the start (S_SETUP), kept from there on
reg p3_opr = 1'b0, p3_divr = 1'b0, p3_nar = 1'b0, p3_nbr = 1'b0, p3ok_r = 1'b0;
wire p3ok_s = p3_opr && (p3_nar || (ca_ezero && ca_z0 && ca_z1 && !ca_m62 && !ca_m63) || p3ok_break_sim) &&
              (p3_nbr || (cb_ezero && cb_z0 && cb_z1 && !cb_m62 && !cb_m63 && !p3_divr) || p3ok_break_sim);
always @(posedge clk) begin
    if (state == S_IDLE) begin
        p3_opr  <= (op <= OP_DIV) && !de_in;
        p3_divr <= (op == OP_DIV);
        p3_nar  <= p3_na;
        p3_nbr  <= p3_nb;
    end
    if (!rst_n) p3ok_r <= 1'b0;
    else if (state == S_SETUP) p3ok_r <= p3ok_s;
end
assign p3ok = (state == S_SETUP) ? p3ok_s : p3ok_r;
// synthesis translate_off
reg p2i_p3_ref = 1'b0;
always @(posedge clk) begin
    if (!rst_n) p2i_p3_ref <= 1'b0;
    else if ((state == S_IDLE) && start)
        p2i_p3_ref <= p3ok_now;
    if (rst_n && (p3ok !== p2i_p3_ref))
        $fatal(1, "P2I XCLS MISMATCH (safe): %b, was %b (op %0d state %0d)", p3ok, p2i_p3_ref, r_op, state);
end
// synthesis translate_on
// synthesis translate_off
integer umx3_bad = 0;
always @(posedge clk)
    if (rst_n && p3ok && ((early && ((fl_n[6:3] != 4'd0) || fl_n[1])) ||
                          (done && (f_ie || f_ze || f_oe || f_ue || f_de)))) begin
        umx3_bad = umx3_bad + 1;
        if (umx3_bad <= 5)
            $display("UMX3-CHECK %0d t=%0t op %0d: an operation with p3ok ends with IE ZE OE UE DE = %b%b%b%b%b",
                     umx3_bad, $time, r_op, early ? fl_n[6] : f_ie, early ? fl_n[5] : f_ze,
                     early ? fl_n[4] : f_oe, early ? fl_n[3] : f_ue, early ? fl_n[1] : f_de);
    end
// synthesis translate_on
`else
assign p3ok     = 1'b0;                              // (xcls: an output without a register now)
assign p3ok_now = 1'b0;
`endif

endmodule

`ifdef P2I_CORE_FAST
//==============================================================================
// fpu_sp24 (P2i Lab, the Fast core, 2026-12-16): add, subtract, multiply and divide of two plain numbers (zeros or
// normal numbers of exponent field 3000h-4FFFh) whose significands have at most 24 bits, at 24-bit precision (PC = 0):
// what a program that keeps its numbers in m32 does. fpu_arith takes them too, in 4 to 6 cycles (a division in 16),
// through its 64-bit states; here a sum, a difference or a product is ready in the cycle after the operands
// and a quotient in the fifth one. The result's exponent stays in the extended range: no exception but PE.
//
// The operand state (en) registers:
//   add, subtract: the larger operand, the smaller one shifted right to its exponent (guard, round and sticky bits);
//   multiply: the 48-bit product; divide: dividend, divisor, and the two terms of the divisor's reciprocal.
// The result state: the sum or difference, normalized and rounded; a difference that loses two leading bits or more comes
// from operands whose exponents differ by 0 or 1: exact, only shifted left. A product is normalized by one bit and rounded.
//   divide, B = the divisor's significand in [1, 2), A = the dividend's, doubled when it is below B (the quotient is then
//   in [1, 2)):  r ~ 1 / B from 64 intervals, r = c0 - c1 * dx (largest error 8.7 * 2^-18, tried on the 2^23 divisors);
//   q0 = A * r; rem = A - q0 * B, exact; m = q0 + rem * r, rounded to 24 bits of fraction: less than 0.6 unit from the
//   quotient; the sign of A - m * B, exact, gives the quotient's 25 leading bits (m or m - 1), its being zero the sticky
//   bit. The registers of the operand state hold during S_OPW and every later register loads in every cycle: each one
//   is right from the cycle after its inputs are.
module fpu_sp24 (
    input             clk,
    input             rst_n,
    input             en,          // an operand state of fpu_core
    input             go,          // ...in which an operation of this unit starts
    input             run,         // fpu_core waits for the result (S_OPW)
    input      [1:0]  op,          // fpu_arith's OP_ADD, OP_SUB, OP_MUL, OP_DIV
    input             rev,         // b - a, b / a
    input      [39:0] a,           // { sign, exponent, the significand's 24 high bits }
    input      [39:0] b,
    input             bz,          // P2i Lab (fcvx): b is a zero whose exponent field may be anything
    input      [1:0]  rc,          // RC: 0 nearest even, 1 down, 2 up, 3 toward zero
    input      [2:0]  brk,         // simulation: a broken version (0: none)
    output reg        done,        // the result state
    output     [39:0] z,
    output            pe,
    output            c1           // rounded up
);

// the increment of a rounding (RC, sign, the last bit kept, the guard bit, the sticky bit)
function rnd; input [1:0] m; input s; input l; input g; input k;
    begin
        if (m == 2'd0)      rnd = g && (k || l);
        else if (m == 2'd1) rnd = s && (g || k);
        else if (m == 2'd2) rnd = !s && (g || k);
        else                rnd = 1'b0;
    end
endfunction

//------------------------------------------------------------------------------ the operand state

wire        o_sub = (op == 2'd1);
wire        o_div = (op == 2'd3);

// add, subtract: the larger magnitude and the smaller one, aligned
wire        sa    = a[39] ^ (o_sub && rev);
wire        sb    = b[39] ^ (o_sub && !rev);
wire        lt    = ({ a[38:24], a[22:0] } < { b[38:24], b[22:0] }) && !bz;                  // (bz: fcvx)
wire [14:0] d_ab  = a[38:24] - b[38:24];
wire [14:0] d_ba  = b[38:24] - a[38:24];
wire [14:0] d     = lt ? d_ba : d_ab;
wire [23:0] sml   = lt ? a[23:0] : b[23:0];
// P2i Lab (sp24al, timing only, 2026-12-17): the alignment in two parts: by 4, 8 ... 28 places here, by 0 to 3 in the result
// state (ss below). This state is full (the registers' bypasses, the compare of the two numbers, the shift), the result
// state had two nanoseconds left. The bits that the first part loses: those of sh0's digits below the shift (none of its
// two low bits), each digit's OR taken from both operands before their compare is known.
wire [25:0] sh0   = { sml, 2'b00 };
wire [25:0] sh4a  = (d[3:2] == 2'd3) ? { 12'd0, sh0[25:12] } : (d[3:2] == 2'd2) ? { 8'd0, sh0[25:8] } :
                    (d[3:2] == 2'd1) ? { 4'd0, sh0[25:4] } : sh0;
wire [25:0] sh4b  = d[4] ? { 16'd0, sh4a[25:16] } : sh4a;
wire [6:0]  nza   = { |a[23:22], |a[21:18], |a[17:14], |a[13:10], |a[9:6], |a[5:2], |a[1:0] };
wire [6:0]  nzb   = { |b[23:22], |b[21:18], |b[17:14], |b[13:10], |b[9:6], |b[5:2], |b[1:0] };
wire [6:0]  nz4   = lt ? nza : nzb;
wire        lost4 = |(nz4 & ~(7'h7F << d[4:2]));
wire        far   = (d[14:5] != 10'd0);

reg  [23:0] bs;                     // the larger significand
reg  [25:0] sh4;                    // the smaller one, aligned but for the last 0 to 3 places (dl)
reg  [1:0]  dl;
reg         sk4;                    // bits lost so far
reg         al_brk_sim = 1'b0;
reg  [26:0] ss;                     // the smaller one, aligned: 24 bits, guard, round, sticky
always @(*) begin
    if (dl == 2'd3)      ss = { 3'd0, sh4[25:3], sk4 || ((sh4[2:0] != 3'd0) && (brk != 3'd1) && !al_brk_sim) };
    else if (dl == 2'd2) ss = { 2'd0, sh4[25:2], sk4 || ((sh4[1:0] != 2'd0) && (brk != 3'd1) && !al_brk_sim) };
    else if (dl == 2'd1) ss = { 1'd0, sh4[25:1], sk4 || (sh4[0] && (brk != 3'd1) && !al_brk_sim) };
    else                 ss = { sh4, sk4 };
end
// synthesis translate_off
// P2I SP24AL: the former register, loaded with the whole alignment. +p2i_sp24al_break (simulation only, a broken version
// for this check): the bits lost by the second part are forgotten
initial if ($test$plusargs("p2i_sp24al_break")) al_brk_sim = 1'b1;
wire [25:0] sh1   = (d[4:3] == 2'd3) ? { 24'd0, sh0[25:24] } : (d[4:3] == 2'd2) ? { 16'd0, sh0[25:16] } :
                    (d[4:3] == 2'd1) ? { 8'd0, sh0[25:8] } : sh0;
wire        sk1   = (d[4:3] == 2'd3) ? (sh0[23:2] != 22'd0) : (d[4:3] == 2'd2) ? (sh0[15:2] != 14'd0) :
                    (d[4:3] == 2'd1) ? (sh0[7:2] != 6'd0) : 1'b0;
wire [25:0] sh2   = sh1 >> d[2:0];
wire        sk2   = |(sh1[6:0] & ~(7'h7F << d[2:0]));
reg  [26:0] ss_ref;
reg         ss_on = 1'b0;
always @(posedge clk) begin
    if (en) begin
        ss_ref <= far ? { 26'd0, sml[23] } : { sh2, (sk1 || sk2) && (brk != 3'd1) };
        ss_on  <= 1'b1;
    end
    if (rst_n && ss_on && (ss !== ss_ref)) begin
        $fatal(1, "P2I SP24AL MISMATCH: %h, the former register %h (sh4 %h dl %0d sk4 %b)", ss, ss_ref, sh4, dl, sk4);
    end
end
// synthesis translate_on
reg  [14:0] be;                     // the larger exponent
reg         sg;                     // the sign of the larger operand
reg         es;                     // the magnitudes are subtracted
reg  [1:0]  opr;
// multiply, divide
wire [39:0] num   = rev ? b : a;
wire [39:0] den   = rev ? a : b;
reg  [47:0] mp;                     // the product
reg  [14:0] me;                     // the exponent of a result in [1, 2)
reg         msg, mz;                // its sign; the result is zero
reg  [23:0] dva, dvb;               // the dividend and the divisor
reg  [17:0] rc0;                    // r = rc0 - rp / 2^17, in 2^-18
reg  [28:0] rp;
reg  [29:0] rom;                    // { c0, c1 }
always @(*)
    case (den[22:17])
        6'd0: rom = { 18'd262136, 12'd4033 };
        6'd1: rom = { 18'd258103, 12'd3911 };
        6'd2: rom = { 18'd254193, 12'd3794 };
        6'd3: rom = { 18'd250399, 12'd3682 };
        6'd4: rom = { 18'd246717, 12'd3576 };
        6'd5: rom = { 18'd243141, 12'd3473 };
        6'd6: rom = { 18'd239668, 12'd3376 };
        6'd7: rom = { 18'd236293, 12'd3282 };
        6'd8: rom = { 18'd233011, 12'd3192 };
        6'd9: rom = { 18'd229819, 12'd3105 };
        6'd10: rom = { 18'd226714, 12'd3023 };
        6'd11: rom = { 18'd223691, 12'd2943 };
        6'd12: rom = { 18'd220748, 12'd2867 };
        6'd13: rom = { 18'd217881, 12'd2793 };
        6'd14: rom = { 18'd215088, 12'd2723 };
        6'd15: rom = { 18'd212365, 12'd2654 };
        6'd16: rom = { 18'd209711, 12'd2589 };
        6'd17: rom = { 18'd207122, 12'd2526 };
        6'd18: rom = { 18'd204596, 12'd2465 };
        6'd19: rom = { 18'd202131, 12'd2406 };
        6'd20: rom = { 18'd199725, 12'd2350 };
        6'd21: rom = { 18'd197375, 12'd2295 };
        6'd22: rom = { 18'd195080, 12'd2242 };
        6'd23: rom = { 18'd192838, 12'd2191 };
        6'd24: rom = { 18'd190647, 12'd2142 };
        6'd25: rom = { 18'd188505, 12'd2095 };
        6'd26: rom = { 18'd186410, 12'd2048 };
        6'd27: rom = { 18'd184362, 12'd2004 };
        6'd28: rom = { 18'd182358, 12'd1961 };
        6'd29: rom = { 18'd180397, 12'd1919 };
        6'd30: rom = { 18'd178478, 12'd1879 };
        6'd31: rom = { 18'd176599, 12'd1839 };
        6'd32: rom = { 18'd174760, 12'd1802 };
        6'd33: rom = { 18'd172958, 12'd1764 };
        6'd34: rom = { 18'd171194, 12'd1730 };
        6'd35: rom = { 18'd169464, 12'd1694 };
        6'd36: rom = { 18'd167770, 12'd1661 };
        6'd37: rom = { 18'd166109, 12'd1629 };
        6'd38: rom = { 18'd164480, 12'd1597 };
        6'd39: rom = { 18'd162883, 12'd1566 };
        6'd40: rom = { 18'd161317, 12'd1536 };
        6'd41: rom = { 18'd159781, 12'd1508 };
        6'd42: rom = { 18'd158274, 12'd1480 };
        6'd43: rom = { 18'd156794, 12'd1451 };
        6'd44: rom = { 18'd155343, 12'd1426 };
        6'd45: rom = { 18'd153917, 12'd1399 };
        6'd46: rom = { 18'd152518, 12'd1374 };
        6'd47: rom = { 18'd151144, 12'd1349 };
        6'd48: rom = { 18'd149795, 12'd1326 };
        6'd49: rom = { 18'd148469, 12'd1302 };
        6'd50: rom = { 18'd147167, 12'd1280 };
        6'd51: rom = { 18'd145887, 12'd1258 };
        6'd52: rom = { 18'd144630, 12'd1237 };
        6'd53: rom = { 18'd143393, 12'd1215 };
        6'd54: rom = { 18'd142178, 12'd1195 };
        6'd55: rom = { 18'd140983, 12'd1174 };
        6'd56: rom = { 18'd139809, 12'd1156 };
        6'd57: rom = { 18'd138653, 12'd1136 };
        6'd58: rom = { 18'd137517, 12'd1119 };
        6'd59: rom = { 18'd136399, 12'd1100 };
        6'd60: rom = { 18'd135299, 12'd1083 };
        6'd61: rom = { 18'd134216, 12'd1065 };
        6'd62: rom = { 18'd133151, 12'd1048 };
        6'd63: rom = { 18'd132103, 12'd1033 };
    endcase
wire [14:0] mex   = (o_div && rev) ? b[38:24] : a[38:24];
wire [14:0] mey   = o_div ? ~den[38:24] : b[38:24];
wire [14:0] mes   = mex + mey + { 14'd0, !o_div };      // + 4000h below: ea + eb - 3FFFh, en - ed + 3FFFh

always @(posedge clk) if (en) begin
    bs  <= lt ? b[23:0] : a[23:0];
    sh4 <= far ? 26'd0 : sh4b;
    sk4 <= far ? sml[23] : (lost4 && (brk != 3'd1));
    dl  <= d[1:0];
    be  <= lt ? b[38:24] : a[38:24];
    sg  <= lt ? sb : sa;
    es  <= sa ^ sb;
    opr <= op;
    mp  <= a[23:0] * b[23:0];
    me  <= { !mes[14], mes[13:0] };
    msg <= a[39] ^ b[39];
    mz  <= o_div ? !num[23] : (!a[23] || !b[23]);
    dva <= num[23:0];
    dvb <= den[23:0];
    rc0 <= rom[29:12];
    rp  <= rom[11:0] * den[16:0];
end

//------------------------------------------------------------------------------ the steps of a division

wire [17:0] r     = rc0 - { 6'd0, rp[28:17] };
wire        ge    = (dva >= dvb);
wire [24:0] a2    = ge ? { 1'b0, dva } : { dva, 1'b0 };
reg  [17:0] r_r;
reg         ge_r;
reg  [24:0] a2_r;
reg  [42:0] q0p;                    // A * r, in 2^-41
wire [19:0] q0    = q0p[42:23];     // in 2^-18
wire [43:0] q0b   = q0 * dvb;       // in 2^-41
reg  signed [28:0] rem;             // A - q0 * B, in 2^-41 (its magnitude: below 2^27.3)
wire signed [45:0] q1p = $signed(rem[28:2]) * $signed({ 1'b0, r_r });     // in 2^-57
reg  [25:0] m, m1;                  // the quotient in 2^-24, rounded; less one
wire [49:0] mb    = m * dvb;        // in 2^-47
wire [25:0] rem2  = { a2_r[1:0], 24'd0 } - mb[25:0];
reg         r2_n, r2_z;             // A - m * B: negative, zero
always @(posedge clk) begin
    r_r  <= r;
    ge_r <= ge;
    a2_r <= a2;
    q0p  <= a2 * r;
    rem  <= { a2_r[10:0], 18'd0 } - q0b[28:0];
    m    <= { q0, 6'd0 } + { {13{q1p[45]}}, q1p[45:33] } + { 25'd0, q1p[32] };
    m1   <= m - 26'd1;
    r2_n <= rem2[25];
    r2_z <= (rem2 == 26'd0);
end

reg  [4:1]  dv;                     // a division runs: its steps
always @(posedge clk)
    if (!rst_n) begin
        dv   <= 4'd0;
        done <= 1'b0;
    end else begin
        dv   <= { dv[3:1] & {3{run}}, go && o_div };
        done <= (go && !o_div) || (dv[4] && run);
    end

//------------------------------------------------------------------------------ the result state

wire        isadd = !opr[1];
wire        isdiv = opr[0];         // (of a multiplication or a division)

// add, subtract: bit 26 is the larger operand's integer bit
wire [27:0] s     = es ? ({ 1'b0, bs, 3'd0 } - { 1'b0, ss }) : ({ 1'b0, bs, 3'd0 } + { 1'b0, ss });
wire [23:0] am    = s[27] ? s[27:4] : s[26] ? s[26:3] : s[25:2];
wire        ag    = s[27] ? s[3] : s[26] ? s[2] : s[1];
wire        ak    = s[27] ? (s[2:0] != 3'd0) : s[26] ? (s[1:0] != 2'd0) : s[0];
wire        ai    = rnd((brk == 3'd5) ? 2'd0 : rc, sg, am[0], ag, ak);
wire [24:0] ar    = { 1'b0, am } + { 24'd0, ai };
wire [14:0] bep   = be + 15'd1;
wire [14:0] bem   = be - 15'd1;
wire [14:0] ae    = (s[27] || (s[26] && ar[24])) ? bep : (s[26] || ar[24]) ? be : bem;
// ...two leading bits lost or more (bits 1 and 0 are zero then): the zeros before the leading one of w, then the shift
wire        near  = (s[27:25] == 3'd0);
wire [27:0] w     = { s[26:2], 3'd0 };
wire        n6    = (w[27:24] != 4'd0);
wire        n5    = (w[23:20] != 4'd0);
wire        n4    = (w[19:16] != 4'd0);
wire        n3    = (w[15:12] != 4'd0);
wire        n2    = (w[11:8] != 4'd0);
wire        n1    = (w[7:4] != 4'd0);
wire        n0    = (w[3:0] != 4'd0);
wire        z4    = !(n6 || n5 || n4 || n3);                          // the four high digits are zero
wire [1:0]  zd    = z4 ? (n2 ? 2'd0 : n1 ? 2'd1 : 2'd2) : (n6 ? 2'd0 : n5 ? 2'd1 : n4 ? 2'd2 : 2'd3);
wire [27:0] w16   = z4 ? { w[11:0], 16'd0 } : w;
wire [27:0] w4    = (zd == 2'd3) ? { w16[15:0], 12'd0 } : (zd == 2'd2) ? { w16[19:0], 8'd0 } :
                    (zd == 2'd1) ? { w16[23:0], 4'd0 } : w16;
wire [1:0]  zb    = w4[27] ? 2'd0 : w4[26] ? 2'd1 : w4[25] ? 2'd2 : 2'd3;
wire [27:0] w1    = (zb == 2'd3) ? { w4[24:0], 3'd0 } : (zb == 2'd2) ? { w4[25:0], 2'd0 } :
                    (zb == 2'd1) ? { w4[26:0], 1'b0 } : w4;
wire        nz    = z4 && !(n2 || n1 || n0);                          // an exact zero
wire [14:0] ne    = be - { 10'd0, z4, zd, zb } + ((brk == 3'd4) ? 15'd1 : 15'd0);
wire [39:0] az    = !near ? { sg, ae, 1'b1, ar[22:0] } :
                    nz    ? { es ? (rc == 2'd1) : sg, 39'd0 } : { sg, ne, w1[27:4] };

// multiply, divide
wire        hi    = isdiv ? r2_n : mp[47];
wire [24:0] dq    = (hi && (brk != 3'd3)) ? m1[24:0] : m[24:0];
wire [23:0] mm    = isdiv ? dq[24:1] : hi ? mp[47:24] : mp[46:23];
wire        mg    = isdiv ? dq[0] : hi ? mp[23] : mp[22];
wire        mk    = isdiv ? !r2_z : ((hi && mp[22]) || ((brk != 3'd2) && (mp[21:0] != 22'd0)));
wire        mi    = rnd((brk == 3'd5) ? 2'd0 : rc, msg, mm[0], mg, mk);
wire [24:0] mr    = { 1'b0, mm } + { 24'd0, mi };
wire [14:0] mep   = me + 15'd1;
wire [14:0] mem   = me - 15'd1;
wire [14:0] mze   = isdiv ? (ge_r ? me : mem) : (hi || mr[24]) ? mep : me;
wire [39:0] mdz   = { msg, mz ? 15'd0 : mze, !mz, mr[22:0] };

assign z  = isadd ? az : mdz;
assign pe = isadd ? (!near && (ag || ak)) : (mg || mk);
assign c1 = isadd ? (!near && ai) : mi;
endmodule
`endif
