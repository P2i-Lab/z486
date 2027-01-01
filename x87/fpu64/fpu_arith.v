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
    input      [79:0] a,           // first operand (FILD: a[63:0]; a denormal m32 / m64: fromd, below)
    input      [79:0] b,           // second operand
    input      [1:0]  rc,          // x87 RC: 0 nearest even, 1 down, 2 up, 3 toward zero
    input      [1:0]  pc,          // x87 PC: 0 single (24 bits), 2 double (53), 3 extended (64), 1 reserved
    input             om,          // overflow masked (control word OM)
    input             um,          // underflow masked (control word UM)
    input             de_in,       // an operand was a denormal in its memory format (m32 / m64):
                                   // DE as for a denormal register operand
    input             fast,        // P2i Lab (R22-R24): the Fast setting (fpu_core: t_rate 0), read on
                                   // the start cycle; 0 (the 486 settings) keeps every cycle as before
    input      [1:0]  kz_a,        // P2i Lab (ksel, the Fast core): the start of a multiplication: the zero
    input      [1:0]  kz_b,        // 16-bit chunks at the low end of a's and b's significands, at most 3
    input      [63:0] cv,          // P2i Lab (cvtx): OP_FROMI's integer in its start's clock, where a[63:0] is 0; else 0
`ifdef P2I_CORE_FAST
    input             mo_q,        // P2i Lab (mulop): the operands of a multiplication from their sources: the first one is
    input             mo_r,        // mo_p (mo_q) or mo_s, the second one mo_p (mo_r) or mo_l; which low chunks are zero in each
    input      [63:0] mo_s,
    input      [63:0] mo_p,
    input      [63:0] mo_l,
    input      [2:0]  mo_zs,
    input      [2:0]  mo_zp,
    input      [2:0]  mo_zl,
`endif

    output reg        busy,
    output reg        done,        // one-cycle pulse: z and the flags are valid
    output reg [79:0] z,           // result: sign, exponent, significand (FST m32, m64: the exponent of that format in its low bits, the
                                   // significand rounded to it: fpu_core puts the word together, zone below; FIST m16/m32/m64: z[63:0]
                                   // sign-extended; compare: z[2:0] = { unordered, equal, less })
    output reg        f_ie,
    output reg        f_ze,
    output reg        f_oe,
    output reg        f_ue,
    output reg        f_pe,
    output reg        f_de,
    output reg        f_c1,
    output reg [4:0]  f_q,         // FPREM, FPREM1: { quotient valid (not a NaN, invalid, unsupported
                                   // operand), C2 (partial remainder), Q2, Q1, Q0 }; only those operations read it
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

// P2i Lab (space only, 2026-12-23): THIS UNIT WITH LESS HARDWARE: the same results, flags and clocks for every operation. What changed:
//   xsum    X, Y, R, z and the exponent take their new value through one multiplexer of few sources each, with a coded select and an
//           enable (the cases of the states chose among up to 20 values a bit); a value that no state reads is no longer made
//   rndx    S_RND1 puts the rounded value into X itself; R keeps the unrounded one, times 2, for the results that go back to it
//   xynorm  S_NORMB normalizes the second operand in X, not in Y: the left shifter has one input
//   premx   the remainder of FPREM stays times 2 in R; X takes it
//   qins    a quotient's or a root's bit goes in at its final place (bit 40, 11 or 0 by the precision)
//   sqpre   R of a square root already holds the next two bits of the radicand; X stands still
//   exone   two adders for the exponents (se_sum, stp) in place of about twenty
//   ychunk  one multiplexer for each operand's 16-bit chunks
//   zflag   an exponent of all ones, one less, or zero is a flag of the result, not a value of the exponent register
//   clres   the results that the operands' classes alone give (invalid, infinity, zero, the operand itself) decided once for all operations
//   zone    the memory formats of a result are put together in fpu_core, once
//   fromd   FROMF32 and FROMF64 come for a denormal only (fpu_core converts every other m32 / m64 operand by itself)
//   deadst  S_CMP and S_TOINT2 give invalid results only; states' ways and flags that no operation reaches are gone
//   fbmag   OP_TOIU, new: OP_TOI64 whose negative result stays a magnitude, for FBSTP (fpu_core negated it back)
// The former unit stands complete at the end of this file (simulation only) and works beside this one in fpu_core: check "P2I X87REF",
// every output in every clock in which it counts. +p2i_x87sp_break=N (simulation only): broken versions for it, N at the place of each.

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
localparam [4:0] OP_TOIU   = 5'd24;   // fbmag, 2026-12-23: OP_TOI64 for FBSTP: the integer's magnitude; everything else is OP_TOI64's

localparam [4:0] S_IDLE     = 5'd0;
localparam [4:0] S_ALIGN    = 5'd1;    // add/sub: shift the operand with the smaller exponent (Y) right
localparam [4:0] S_ADD      = 5'd2;
localparam [4:0] S_NORM     = 5'd3;    // normalize X (zero, left shifts), then round or pack
localparam [4:0] S_NORMA    = 5'd4;    // mul/div/sqrt: normalize the first operand (X)
localparam [4:0] S_NORMB    = 5'd5;    // mul/div: normalize the second operand (in X meanwhile: xynorm)
localparam [4:0] S_MUL      = 5'd6;
localparam [4:0] S_MUL_END  = 5'd7;
localparam [4:0] S_DIVSET   = 5'd8;
localparam [4:0] S_DIV      = 5'd9;
localparam [4:0] S_DIV_END  = 5'd10;
localparam [4:0] S_SQRTSET  = 5'd11;
localparam [4:0] S_SQRT     = 5'd12;
localparam [4:0] S_SQRT_END = 5'd13;
localparam [4:0] S_DEN      = 5'd14;   // shift X right by r_dist (subnormal result, integer conversion)
localparam [4:0] S_RND1     = 5'd15;   // rounding
localparam [4:0] S_RND2     = 5'd16;   // rounding decisions
localparam [4:0] S_NEG      = 5'd17;   // FILD: magnitude of a negative integer
localparam [4:0] S_TOINT    = 5'd18;   // FIST: range check and sign
localparam [4:0] S_TOINT2   = 5'd19;   // FIST: the integer indefinite
localparam [4:0] S_ADDNEG   = 5'd20;   // add/sub: magnitude of a negative difference
localparam [4:0] S_CMP      = 5'd21;   // FCOM/FUCOM with an operand of unsupported format
localparam [4:0] S_NAN      = 5'd22;   // two NaNs of the same kind: the larger significand
localparam [4:0] S_OUT      = 5'd23;   // sign, exponent and significand into z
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

//------------------------------------------------------------------------------ state

reg [4:0]  state;
reg [6:0]  count;
reg [4:0]  r_op;
reg [5:0]  r_steps;               // FPREM: quotient bits - 1
reg        r_c2;                  // FPREM: partial remainder
reg        r_qv;                  // FPREM: the quotient bits are meaningful
reg [1:0]  r_rc;
reg [1:0]  r_pc;
reg        r_om, r_um;
reg        r_dein;                // de_in
reg        r_fast;                // fast (R22-R24)
reg        r_sign;                // sign of the result (first operand's sign before a compare)
reg        r_sb;                  // second operand's sign
reg        r_sub;                 // add/sub: magnitude subtraction
reg [14:0] r_ea;                  // exponent field of the first operand
reg [17:0] r_eb;                  // ...of the second one; from S_NORMB on, FPREM's normalized modulus's (signed)
reg [17:0] r_exp;                 // exponent of the value in X (signed; bias 3FFFh, or rebased for f32/f64)
reg        r_ek, r_e1, r_ex;      // zflag: S_OUT's exponent is not r_exp but 0, all ones (r_e1), or one less than that (r_ex)
reg [6:0]  r_dist;                // the right shift of S_ALIGN, S_DEN (at most 68)
reg [66:0] X;                     // working significand (bits 66:0 of the 68-bit frame)
reg        r_cy;                  // S_RND2: the rounding carried out of X (its bit 67; X is 1.0 then)
reg [66:0] Y;                     // second significand: smaller operand, multiplier, divisor
reg [67:0] R;                     // div/sqrt remainder; twice the unrounded value after S_RND1 (rndx)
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
reg        r_dm1;                 // exone: S_DIV's first clock takes 1 off the exponent (the dividend was the smaller one)
reg        r_sqo;                 // sqpre: the radicand is the significand itself (odd biased exponent), not twice it
reg        r_de;
reg        r_den;                 // second rounding of a tiny result, after its denormalization
reg        r_rnz, r_c1r;          // last rounding increment: inexact, rounded up
reg        r_in2;                 // R20: the state is S_RND2
reg        r_ea0, r_ea1;          // R20: S_RND2's result is early, without / with a rounding carry
reg [17:0] r_expp;                // R20: r_exp + 1, the exponent after a rounding carry
reg        r_cge, r_caz;          // significand compare in S_SETUP: first >= second, equal
// classes of the operands, registered on the start cycle
// P2i Lab (xcls, timing only, 2026-12-17): registered with the operands: is the exponent all ones, is it 0, are the significand's
// bits 31:0 and 61:32 zero, its bits 62 and 63. The classes are one gate behind these. They were registered themselves, at the end of
// the operand's own way. Check "P2I XCLS". +p2i_xcls_break=N (simulation only, broken versions for it): 1, bits 61:32 count as
// zero; 2, FPTAN's and FSIN's modulus has the class of the other operand; 3, a denormal second operand is not told.
reg        ca_emax, ca_ezero, ca_z0, ca_z1, ca_m62, ca_m63;
reg        cb_emax, cb_ezero, cb_z0, cb_z1, cb_m62, cb_m63;
reg  [1:0] kb_r;                      // (zshr) the second operand's zero chunks, counted at the start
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

// +p2i_x87sp_break=N (above)
reg  [5:0] sp_brk = 6'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_x87sp_break=%d", sp_brk)) sp_brk = 6'd0;
// synthesis translate_on

//------------------------------------------------------------------------------ operands (start cycle)

wire        sa = a[79];
wire [14:0] ea = a[78:64];
wire [63:0] ma = a[63:0];
wire        sb = b[79];
wire [14:0] eb = b[78:64];
wire [63:0] mb = b[63:0];

// P2i Lab (zshr, space only, 2026-12-23): the tests of X for zeros share their pieces. xl0..xl3: the four groups of 16 bits, without the top bits
// of FIST's 16 and 32 bits (X[18], X[34]) and without X[66]; xz: groups 0 to 2; kzf: how many of them are zero, from the bottom. The second operand's
// are counted at the start only (kb_r, the count that comes with the operand): a multiplication reads it in S_SETUP and S_NORMA, where Y still is
// the start's operand; nothing else reads it. Check "P2I ZSHR": the former tests, in every clock. +p2i_x87sp_break=34, 36 (broken versions): a
// single zero chunk of the second operand is not counted; bit 33 is not looked at.
wire        xl0 = (X[17:3]  == 15'd0);
wire        xl1 = (X[32:19] == 14'd0) && (!X[33] || (sp_brk == 6'd36));
wire        xl2 = (X[50:35] == 16'd0);
wire        xl3 = (X[65:51] == 15'd0);
wire [2:0]  xz  = { xl2, xl1 && !X[34], xl0 && !X[18] };
function [1:0] kzf; input [2:0] z; kzf = { z[1] && z[0], z[0] && (!z[1] || z[2]) }; endfunction

//------------------------------------------------------------------------------ decisions (S_SETUP)

wire op_add  = (r_op == OP_ADD) || (r_op == OP_SUB);
wire op_mul  = (r_op == OP_MUL);
wire op_div  = (r_op == OP_DIV);
wire op_sqrt = (r_op == OP_SQRT);
wire op_rnd  = (r_op == OP_RNDINT);
wire op_fi   = (r_op == OP_FROMI);
wire op_ff   = (r_op == OP_FROMF32) || (r_op == OP_FROMF64);
wire op_tof  = (r_op == OP_TOF32) || (r_op == OP_TOF64);
wire op_cmp  = (r_op == OP_CMP) || (r_op == OP_UCMP);
wire op_sc   = (r_op == OP_SCALE);
wire op_xt   = (r_op == OP_XTRACT);
wire op_tred = (r_op == OP_TRED);
wire op_prem = (r_op == OP_PREM) || (r_op == OP_PREM1) || op_tred;
wire prem1   = (r_op == OP_PREM1) || op_tred;               // the quotient rounded to nearest
wire two_ops = op_add || op_mul || op_div || op_cmp || op_sc || (op_prem && !op_tred);
wire se_set  = (state == S_SETUP);

// The simulation switches of the shortcuts that the unit does not take at the 486 settings (their ways are used then), and the
// broken versions of their checks. (Gone on 2026-12-23, deadst, with the ways that only they took: +p2i_r5_off, r16_off, r17_off,
// r18_off, r20_off, r5_break, m4_break, r17_break=2, r20_break=3.)
reg       prempd_off_sim = 1'b0;        // P2i Lab (prempd): +p2i_prempd_off (simulation): the pseudo-denormal stays one
// R16 (P2i Lab): +p2i_r16_break=N, a broken version for the checks:
// 1 the carry out of S_ADD keeps the exponent, 2 the compare in S_SETUP inverts "less",
// 3 S_TOINT does not negate a negative integer
reg [1:0] r16_break_sim = 2'd0;
// R17 (P2i Lab): +p2i_r17_break=N, a broken version for the checks: 1 the exponent of S_NORM's packed value is one too high,
// 3 a left shift of 32 positions takes 16 off the exponent, 4 a right shift drops the sticky bits of its 16-position steps,
// 5 an exact zero of S_NORM is packed positive
reg [2:0] r17_break_sim = 3'd0;
// R18 (P2i Lab): +p2i_r18_break, a broken version for the checks (S_MUL_END leaves out the sticky bits of its own add)
reg       r18_break_sim = 1'b0;
// R20 (P2i Lab): +p2i_r20_break=N, a broken version for the checks: 1 z_n packs the exponent before the
// rounding carry, 2 fl_n without PE
reg [1:0] r20_break_sim = 2'd0;
// R11 (P2i Lab, simulation switches): +p2i_r11_off, 65 quotient / root bits at every precision (as
// before R11); +p2i_r11_break=N, a broken version for the checks: 1 a shortened division or root
// without the remainder in its sticky bit, 2 one bit fewer (the rounding bit lost), 3 a shortened
// root without the radicand bits not yet read in its sticky bit
reg       r11_off_sim = 1'b0;
reg [1:0] r11_break_sim = 2'd0;
// R22 (P2i Lab, mul27, simulation switches): +p2i_mul27_off, every multiplication through S_MUL as
// before; +p2i_mul27_break, a broken version for the checks (S_M27 keeps the exponent of a product
// whose top bit is clear: those results twice too large)
reg       m27_off_sim = 1'b0;
reg       m27_break_sim = 1'b0;
// R23 (P2i Lab, setsh, simulation switches): +p2i_setsh_off, the alignment of add / sub and FIST's
// right shift in S_ALIGN / S_DEN as before; +p2i_setsh_break=N, a broken version for the checks:
// 1 S_SETUP's shift drops its sticky bits, 2 FIST's shift one position too far
reg       sh_off_sim = 1'b0;
reg [1:0] sh_break_sim = 2'd0;
// R24 (P2i Lab, toi1, simulation switches): +p2i_toi1_off, FIST's range check and sign in S_TOINT
// as before; +p2i_toi1_break, a broken version for the checks (S_RND2 does not negate a negative
// integer)
reg       t1_off_sim = 1'b0;
reg       t1_break_sim = 1'b0;
// R25 (P2i Lab, rnd1m, simulation switches; Fast core only): +p2i_rnd1m_off, the rounding in S_RND1
// and S_RND2 as before; +p2i_rnd1m_break=N, a broken version for the checks: 1 a tie is not rounded
// to even, 2 the carry of the increment is lost, 3 PE is lost, 4 the range also takes an r_exp in
// [0, 1FFFh] (a tiny result then skips its denormalization; R25-BAND reports it)
reg       rm_off_sim = 1'b0;
reg [2:0] rm_break_sim = 3'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_prempd_off")) prempd_off_sim = 1'b1;
    if (!$value$plusargs("p2i_r16_break=%d", r16_break_sim)) r16_break_sim = 2'd0;
    if (!$value$plusargs("p2i_r17_break=%d", r17_break_sim)) r17_break_sim = 3'd0;
    if ($test$plusargs("p2i_r18_break")) r18_break_sim = 1'b1;
    if (!$value$plusargs("p2i_r20_break=%d", r20_break_sim)) r20_break_sim = 2'd0;
    if ($test$plusargs("p2i_r11_off")) r11_off_sim = 1'b1;
    if (!$value$plusargs("p2i_r11_break=%d", r11_break_sim)) r11_break_sim = 2'd0;
    if ($test$plusargs("p2i_mul27_off")) m27_off_sim = 1'b1;
    if ($test$plusargs("p2i_mul27_break")) m27_break_sim = 1'b1;
    if ($test$plusargs("p2i_setsh_off")) sh_off_sim = 1'b1;
    if (!$value$plusargs("p2i_setsh_break=%d", sh_break_sim)) sh_break_sim = 2'd0;
    if ($test$plusargs("p2i_toi1_off")) t1_off_sim = 1'b1;
    if ($test$plusargs("p2i_toi1_break")) t1_break_sim = 1'b1;
    if ($test$plusargs("p2i_rnd1m_off")) rm_off_sim = 1'b1;
    if (!$value$plusargs("p2i_rnd1m_break=%d", rm_break_sim)) rm_break_sim = 3'd0;
end
// synthesis translate_on
// P2i Lab (optoi, timing only, 2026-12-17): whether the operation gives an integer, registered with the operation itself: decoded from
// r_op it stood in front of the right shifter's distance in S_SETUP, where the shift, its sticky bit and X's select follow.
// Check "P2I OPTOI" (simulation). +p2i_optoi_break=1 (simulation only, a broken version for it): not for 64-bit integers.
// (exone, 2026-12-23: op_int_r, the same or FRNDINT: the operations whose right shift is 403Eh - exponent)
reg  op_toi_r, op_int_r;
wire op_toi  = op_toi_r;
reg  optoi_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_optoi_break")) optoi_break_sim = 1'b1;
always @(posedge clk)
    if (rst_n && (state != S_IDLE) && ((op_toi !== ((r_op == OP_TOI16) || (r_op == OP_TOI32) || (r_op == OP_TOI64) || (r_op == OP_TOIU))) ||
                                       (op_int_r !== ((r_op == OP_TOI16) || (r_op == OP_TOI32) || (r_op == OP_TOI64) || (r_op == OP_TOIU) || (r_op == OP_RNDINT)))))
        $fatal(1, "P2I OPTOI MISMATCH: to an integer %b (%b), operation %0d (state %0d)", op_toi, op_int_r, r_op, state);
// synthesis translate_on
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
wire nan_b    = (ca_snan && !nb_snan) ? nb_nan : !ca_nan;

// effective signs
wire sb_eff   = r_sb ^ r_op[0];                    // (OP_SUB: read for an addition or a subtraction only)
wire sign_xor = r_sign ^ r_sb;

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
initial if (!$value$plusargs("p2i_xexp_break=%d", xexp_break_sim)) xexp_break_sim = 2'd0;
// synthesis translate_on
wire [17:0]        ea_eff = { 3'd0, r_ea[14:1], (xexp_break_sim == 2'd1) ? r_ea[0] : r_ea_b0 };
wire [17:0]        eb_eff = { r_eb[17:1], (xexp_break_sim == 2'd1) ? r_eb[0] : r_eb_b0 };
wire [15:0]        xd_ab  = { 1'b0, ea_eff[14:0] } - { 1'b0, eb_eff[14:0] };
wire [15:0]        xd_ba  = { 1'b0, eb_eff[14:0] } - { 1'b0, ea_eff[14:0] };
wire               e_ge   = !xd_ab[15];
wire               e_gt   = xd_ba[15];                     // (exone: the borrows tell the order: no compare beside them)
wire               e_eq   = e_ge && !e_gt;
wire [15:0]        ei_d   = 16'h403E - { 1'b0, ea_eff[14:0] };     // FIST, FRNDINT: the right shift that leaves an integer
wire               ei_gt  = ei_d[15];                      // the exponent is above 403Eh
wire               ei_eq  = (ei_d == 16'd0);
function xd6;                                              // a distance of 64 and more
    input [14:0] d;
    xd6 = (d[14:6] != 9'd0);
endfunction
function [3:0] xd3;                                        // the shifter's low four bits: those of 68 from there on
    input [14:0] d;
    input        lim;
    xd3 = (((d[14:7] != 8'd0) || (d[6] && (d[5:2] != 4'd0))) && lim) ? 4'd4 : d[3:0];
endfunction

// P2i Lab (clres, space only, 2026-12-23): THE RESULTS THAT THE CLASSES GIVE, for an operation that is no compare, no conversion from memory
// and not to an integer, with no NaN and no operand of unsupported format. Invalid: inf - inf, inf x 0, inf / inf, 0 / 0, the root of a negative
// number (but -0), 0 x 2^inf, inf x 2^-inf, inf rem b, a rem 0. An infinity, or a zero: written as a constant (the operand itself where
// each operation's case kept it: the same bits). The first operand as it is: FPREM of a zero, or by an infinity; FRNDINT of an integer.
// FPTAN's modulus (op_tred) has no class. +p2i_x87sp_break=14 (a broken version): a number divided by an infinity is not told.
wire cb_mz    = cb_zero && (!op_tred || (xcls_break_sim == 2'd2));
wire cl_inv   = (op_add && ca_inf && cb_inf && (r_sign != sb_eff)) || (op_mul && ((ca_inf && cb_zero) || (ca_zero && cb_inf))) ||
                (op_div && ((ca_inf && cb_inf) || (ca_zero && cb_zero))) || (op_sqrt && r_sign && !ca_zero) ||
                (op_sc && cb_inf && (r_sb ? ca_inf : ca_zero)) || (op_prem && (ca_inf || cb_mz));
wire cl_inf   = (ca_inf && !op_prem) || (cb_inf && (op_add || op_mul || (op_sc && !r_sb))) || (cb_zero && op_div);
wire cl_zero  = (ca_zero && !op_add && !op_prem) || (cb_zero && op_mul) || (cb_inf && (op_div || (op_sc && r_sb)) && (sp_brk != 6'd14));
wire cl_opd   = (op_prem && (ca_zero || (cb_inf && (!op_tred || (xcls_break_sim == 2'd2))))) || (op_rnd && (ei_gt || ei_eq));
wire cl_dz    = op_div && cb_zero && !ca_inf;      // x / 0: ZE alone, even for a denormal x (as the real x87)

// FSCALE: the magnitude of the factor trunc(b), saturated at 65536 (a larger factor gives the
// same results: every finite result has overflowed or underflowed by then)
wire [3:0]  sc_d   = 4'hE - r_eb[3:0];                     // 400Eh - r_eb
wire [16:0] sc_mag = (r_eb[14:0] >= 15'h400F) ? 17'h10000 : (r_eb[14:0] < 15'h3FFF) ? 17'd0 :
                     { 1'b0, Y[66:51] >> sc_d };

//------------------------------------------------------------------------------ rounding

wire        rn   = (r_rc == 2'd0);
// directed mode that rounds this sign away from zero (down for negative, up for positive)
wire        rdir = r_sign ? (r_rc == 2'd1) : (r_rc == 2'd2);
wire        p80  = (r_pc == 2'd3) || (r_pc == 2'd1);
wire        p32  = (r_pc == 2'd0);
wire        p64  = (r_pc == 2'd2);
// rounding bits in the 68-bit frame: below bit 3 (64 bits), 14 (53 bits) or 43 (24 bits)
wire [66:0] rnd_mask = p80 ? 67'h7 : p32 ? 67'h7FFFFFFFFFF : 67'h3FFF;
wire [66:0] rnd_half = p80 ? 67'h4 : p32 ? 67'h40000000000 : 67'h2000;
wire [66:0] rnd_lsb  = p80 ? 67'h8 : p32 ? 67'h80000000000 : 67'h4000;
wire [66:0] rnd_inc  = rn ? rnd_half : (rdir ? rnd_mask : 67'd0);

// R11 (P2i Lab): a division or a square root stops at the precision control: 25 quotient / root
// bits at PC = 24 (the 24 bits and the rounding bit), 54 at PC = 53, 65 at 64 bits and at the
// reserved PC = 1 (as before). They stand at the top of the significand (qins), zeros below, and the
// rest is the sticky bit: the remainder not zero, and for a root also the
// radicand bits not read yet (none after 65 or 54 steps). The exact quotient or root is above
// the bits computed exactly when that sticky bit is set, and every bit below the rounding bit
// only counts through that OR (rounding, a tiny result's shift with sticky, PE, C1): the same
// results as the 65 bits, 40 steps fewer at PC = 24, 11 at PC = 53. FPREM / FPREM1 / TRED keep
// their own count (op_prem, r_pc = 3); the microcode and the conversions run at PC = 3.
wire        r11_24   = !r11_off_sim && p32;
wire        r11_53   = !r11_off_sim && p64;
wire        r11_64   = !r11_24 && !r11_53;
wire        r11_b2   = (r11_break_sim == 2'd2);
wire [6:0]  r11_last = r11_24 ? (r11_b2 ? 7'd23 : 7'd24) : r11_53 ? (r11_b2 ? 7'd52 : 7'd53) : 7'd64;
wire        r11_rem  = (R != 68'd0) && !((r11_break_sim == 2'd1) && (r11_24 || r11_53));
// (sqpre: X stands still: behind 25 steps R holds the 26th pair of the radicand, X[15:3] what comes after it, or its last bit too)
wire        r11_rad  = (state == S_SQRT_END) && r11_24 && (X[15:3] != 13'd0) && (r11_break_sim != 2'd3);
wire        r11_st   = r11_rem || r11_rad;
wire        x_half   = |(X & rnd_half);
wire        x_below  = |(X & (rnd_mask >> 1));
wire        x_lsb    = |(X & rnd_lsb);
wire        x_rnz    = |(X & rnd_mask);
wire        x_tie    = rn && x_half && !x_below;
wire        x_c1     = rn ? (x_half && (x_below || x_lsb)) : (rdir && x_rnz);

wire [63:0] sig_mask = p80 ? 64'd0 : p32 ? 64'h000000FFFFFFFFFF : 64'h00000000000007FF;
wire [63:0] sig_lsb  = p80 ? 64'd1 : p32 ? 64'h0000010000000000 : 64'h0000000000000800;
// R20 (P2i Lab): the early result of S_RND2, for a result in range (S_RND2's last branch, where R5
// packs it). S_RND1 registers the decisions that do not depend on the rounding carry: in range
// without a carry when 0 < r_exp <= emax, with a carry (exponent + 1) when 0 <= r_exp < emax; never
// for FIST, FRNDINT, the second rounding of a tiny result, FPREM (S_OUT)
// (exone: emax, the largest biased exponent of the result's format, is FEh, 7FEh or 7FFEh: above it by a higher bit, or by all ones)
wire        e20_other = op_int_r || r_den || op_prem;
wire        em_32  = op_tof && !r_op[0];
wire        em_hi  = (r_exp[17:15] != 3'd0) || (op_tof && (r_exp[14:11] != 4'd0)) || (em_32 && (r_exp[10:8] != 3'd0));
wire        em_a1  = (&r_exp[7:1]) && (em_32 || (&r_exp[10:8])) && (op_tof || (&r_exp[14:11]));        // emax, or emax + 1
// S_RND2's choice, for the results that go on there: too small for the format, or too large
wire        rd_tiny = r_exp[17] || ((r_exp[16:0] == 17'd0) && !r_cy);
wire        rd_ovf  = !op_prem && !(r_cy ? r_ea1 : r_ea0);             // (r_ea0, r_ea1: in range; FPREM's results are never too large)
// R24 (P2i Lab, toi1): at Fast, FIST's S_RND2 also does S_TOINT's work, the range check and the two's
// complement of the rounded magnitude, and gives done from there: one cycle less (rndx: both states read X, through the same gates)
wire        t1_go  = r_fast && !t1_off_sim && op_toi && (state == S_RND2);
wire        ti_fin = ((state == S_RND2) && op_toi) || (state == S_TOINT);
// FIST range: positive up to 2^(n-1) - 1, negative up to 2^(n-1); by pieces, the same ones for the three sizes
wire        ti_l   = xl0;
wire        ti_m   = xl1;
wire        ti_h   = xl2 && xl3;
wire        ti_ovf = (r_op == OP_TOI16) ? (!(ti_h && !X[66] && !X[34] && ti_m) || (X[18] && !(r_sign && ti_l))) :
                     (r_op == OP_TOI32) ? (!(ti_h && !X[66]) || (X[34] && !(r_sign && ti_l && !X[18] && ti_m))) :
                                          (X[66] && !(r_sign && ti_h && !X[34] && ti_m && !X[18] && ti_l));
// (fbmag, 2026-12-23: OP_TOIU keeps the magnitude; +p2i_x87sp_break=17, a broken version for "P2I X87REF": it does not)
wire        ti_neg = r_sign && !(r_op[4] && (sp_brk != 6'd17)) && !(t1_break_sim && (state == S_RND2)) && !((r16_break_sim == 2'd3) && (state == S_TOINT));

//------------------------------------------------------------------------------ shared units

// main adder: p + q or p - q (68 bits); for a subtraction add_r[68] = 1 means p >= q
// P2i Lab (premx, sqpre, 2026-12-23): R holds twice the remainder in S_PREM1RND, X the remainder in S_PREM1SUB; a root's step takes R as it is,
// against 4 x root + 1, whose 1 stands at the place of the root's next bit (qins). In S_RND2 a result too large for its format, rounded
// toward zero, is 0 - the last place of its precision: all ones from there up. +p2i_x87sp_break=10 (a broken version for premx): S_PREM1RND
// takes the remainder, not twice it.
// P2i Lab (apsel, space only, 2026-12-23): two gates from a register to this adder, no more than before: one from the state to each half of a choice,
// one that chooses. The second operand's fourth place (A_0) stands in S_RND1 and S_RND2 alone (rd_c): the last place of a result too large, and in the
// 486 core the rounding's increment (the Fast core has an adder of its own for it, below), each a function of six registers. Where nobody reads the
// sum it is 0 - X. Check: "P2I X87REF". +p2i_x87sp_break=39 (a broken version, the 486 core): the increment is the result's last place.
localparam [1:0] A_0 = 2'd0, A_X = 2'd1, A_R = 2'd2, A_Y = 2'd3, A_S = 2'd2;
wire [1:0]  ap_c    = { (state == S_DIV) || (state == S_SQRT) || ((state == S_PREM1RND) && (sp_brk != 6'd10)) || (state == S_PREM1SUB),
                        se_set || (state == S_DIVSET) || (state == S_ADD) || (state == S_RND1) || (state == S_PREM1SUB) ||
                        ((state == S_PREM1RND) && (sp_brk == 6'd10)) };
wire [1:0]  aq_c    = { se_set || (state == S_DIVSET) || (state == S_ADD) || (state == S_DIV) || (state == S_PREM1RND) || (state == S_SQRT),
                        !((state == S_SQRT) || (state == S_RND1) || ((state == S_RND2) && !op_toi)) };
wire [67:0] sq_q    = { 1'b0, Q[64:0], 2'b00 } | { 27'd0, r11_24, 28'd0, r11_53, 10'd0, r11_64 };
wire [67:0] rd_max  = { 24'd0, p32, 28'd0, p64, 10'd0, p80, 3'd0 };
`ifdef P2I_CORE_FAST
wire [67:0] rd_c    = rd_max;
`else
wire [67:0] rd_c    = ((state == S_RND1) && (sp_brk != 6'd39)) ? { 1'b0, rnd_inc } : rd_max;
`endif
reg  [67:0] add_p, add_q;
always @(*) begin
    case (ap_c)
    A_X:     add_p = { 1'b0, X };
    A_R:     add_p = R;
    A_Y:     add_p = { 1'b0, Y };
    default: add_p = 68'd0;
    endcase
    case (aq_c)
    A_X:     add_q = { 1'b0, X };
    A_S:     add_q = sq_q;
    A_Y:     add_q = { 1'b0, Y };
    default: add_q = rd_c;
    endcase
end
`ifdef P2I_CORE_FAST
wire        add_sub = !((state == S_ADD) && !r_sub);
`else
wire        add_sub = !(((state == S_ADD) && !r_sub) || (state == S_RND1));
`endif
wire [68:0] add_r  = { 1'b0, add_p } + { 1'b0, add_q ^ {68{add_sub}} } + { 68'd0, add_sub };
wire        add_z  = (add_r[67:0] == 68'd0);

// R25 (P2i Lab, rnd1m): at Fast, S_RND1 also does S_RND2's last branch (a result in range: R5 and
// R20) on X + rnd_inc: the significand rounded at the precision (the
// tie's lsb cleared, 1.0 for a carry out), the exponent + the carry, PE and C1 from X (x_rnz,
// x_c1), and done from there with early in that cycle: fpu_core writes the result back and may take
// the next command in it (R19), one cycle less for every rounded result in range. The decision does
// not wait for the adder: r_rmb, registered in the cycle before S_RND1, says that r_exp was in
// [2000h, 5FFFh] then, and the states that go to S_RND1 move r_exp by +1 at most (S_ADD's
// carry) or down by 63 at most (S_NORM's shift, S_MUL_END, R18, S_M27; S_DIV / S_SQRT's
// end keep it): 0 < r_exp < 7FFEh in S_RND1, in range with or without the carry, in the extended
// format. r_rmgo, from the start: add, sub, mul, div, sqrt
// (FIST, FRNDINT, FPREM, FSCALE and the conversions keep S_RND2);
// r_den: never for a tiny result's second rounding. With r_rmb registered, rm_go
// is a state decode and one register: early stays as short as R20's.
wire [17:0] e_p1    = r_exp + 18'd1;      // (its own adder: z_n goes on through fpu_core in the same clock)
wire [14:0] r_en    = (r_cy && (r20_break_sim != 2'd1)) ? r_expp[14:0] : r_exp[14:0];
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
wire [67:0] rnd_s   = { 1'b0, X } + { 1'b0, rnd_inc[66:43], rnd_inc[42] && !rndadd_break_sim, rnd_inc[41:0] };
// synthesis translate_off
integer p2i_rndadd_n = 0;
always @(posedge clk)
    if (rst_n && (state == S_RND1)) begin
        if (rnd_s !== { 1'b0, X } + { 1'b0, rnd_inc })
            $fatal(1, "P2I RNDADD MISMATCH: %h rounded to %h, by the increment %h", X, rnd_s, rnd_inc);
        p2i_rndadd_n = p2i_rndadd_n + 1;
    end
final $display("[z486] rndadd coverage: results rounded in S_RND1 %0d", p2i_rndadd_n);
// synthesis translate_on
`else
wire        rm_go   = 1'b0;
wire [67:0] rnd_s   = add_r[67:0];
`endif
// (rndx: a carry leaves zeros above the rounding bits, X being below 2^67 and the increment below the last place: the 1 of 1.0 is put in,
// without a select)
wire        rnd_cy  = rnd_s[67] && (rm_break_sim != 3'd2);
wire [63:0] rnd_sig = (rnd_s[66:3] & ~sig_mask & ~((x_tie && (rm_break_sim != 3'd1)) ? sig_lsb : 64'd0)) | { rnd_cy, 63'd0 };
wire [14:0] rm_exp  = rnd_cy ? e_p1[14:0] : r_exp[14:0];
assign early = (r_in2 && (r_cy ? r_ea1 : r_ea0)) || rm_go;
assign z_n   = rm_go ? { r_sign, rm_exp, rnd_sig } : { r_sign, r_en, X[66:3] };
assign fl_n  = rm_go ? { 4'd0, x_rnz && (rm_break_sim != 3'd3), r_de, x_c1 } : { 4'd0, r_rnz && (r20_break_sim != 2'd2), r_de, r_c1r };

// right shifter (R17, P2i Lab): the whole distance r_dist (at most 68) in one cycle, first
// 16 x r_dist[5:4] positions (64 when r_dist[6]: r_dist is then 64 to 68), then r_dist[3:0];
// every bit shifted out goes into the sticky bit 0
// R23 (P2i Lab, setsh): at Fast, S_SETUP itself shifts as S_ALIGN / S_DEN would in the next cycle, by
// the distance of the registered exponents (the operand with the smaller exponent, for add /
// sub; 403Eh - ea, FIST's integer part) in R17's one-cycle shifter: add / sub go on to S_ADD, FIST to
// S_RND1, one cycle less
wire        sh_set   = r_fast && !sh_off_sim && se_set;
// (xexp: three distances, FIST's and the two of an addition; the larger exponent is known last)
// (exone: r_dist takes the same distance in S_SETUP, for S_ALIGN and S_DEN)
wire [14:0] xd_i     = ei_d[14:0] + ((sh_break_sim == 2'd2) ? 15'd1 : 15'd0);
wire        xd_lim   = (xexp_break_sim != 2'd2);
wire [6:0]  xd_oth   = !se_set ? r_dist : { xd6(xd_i), xd_i[5:4], xd3(xd_i, xd_lim) };         // no addition in S_SETUP
(* keep *) wire xd_add = se_set && !op_int_r;
wire [6:0]  xd_sab   = xd_add ? { xd6(xd_ab[14:0]), xd_ab[5:4], xd3(xd_ab[14:0], xd_lim) } : xd_oth;
wire [6:0]  xd_sba   = xd_add ? { xd6(xd_ba[14:0]), xd_ba[5:4], xd3(xd_ba[14:0], xd_lim) } : xd_oth;
// P2i Lab (shfar, timing only, both cores, 2026-12-24): A SHIFT BY 64 AND MORE. Bit 6 of the distance was "one of the nine upper bits of the exponents'
// difference is set", of the larger exponent's side: three gates behind the carry chain, in front of 59 readers and the whole shifter (-4.46 ns). It is a
// chain's last carry now: a - b - 64 is not negative, one chain a side, and either side will do (the difference is below 0 on the other one, or so far below it
// that its own side tells the same). An integer's shift (FIST, FRNDINT) comes from the exponent's bits. Check "P2I SHFAR": the former bit, whenever the unit
// works. +p2i_shfar_break=N (simulation only, broken versions for it): 1, a second operand with the larger exponent is not told; 2, an integer's shift is not.
function far64;                                            // a - b is 64 or more: the constant -64 goes into the chain's two operands
    input [14:0] p;
    input [14:0] q;
    reg   [15:0] v, w, m, n;
    reg   [16:0] s;
    begin
        v = { 1'b0, p };
        w = { 1'b1, ~q };
        m = { ~(v[15:6] ^ w[15:6]), v[5:0] };
        n = { v[14:6] | w[14:6], 1'b0, w[5:0] };
        s = { m, 1'b1 } + { n, 1'b1 };                     // (the carry in, + 1)
        far64 = !s[16];
    end
endfunction
reg  [1:0]  shfar_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_shfar_break=%d", shfar_break_sim)) shfar_break_sim = 2'd0;
// synthesis translate_on
wire        xf_ab    = far64(ea_eff[14:0], eb_eff[14:0]);
wire        xf_ba    = far64(eb_eff[14:0], ea_eff[14:0]) && (shfar_break_sim != 2'd1);
// (403Eh less the exponent has an upper bit set: not for 3FFFh to 403Eh)
wire        xf_i     = (sh_break_sim == 2'd2) ? xd6(xd_i) :
                       !((ea_eff[14:0] == 15'h3FFF) || ((ea_eff[14:6] == 9'h100) && (ea_eff[5:0] != 6'h3F))) && (shfar_break_sim != 2'd2);
wire        xf_oth   = se_set ? xf_i : r_dist[6];
wire [6:0]  rsh_d    = { xd_add ? (xf_ab || xf_ba) : xf_oth, e_ge ? xd_sab[5:0] : xd_sba[5:0] };
// synthesis translate_off
longint     p2i_shf_n [0:2] = '{default: 0};
always @(posedge clk) if (rst_n && (state != S_IDLE)) begin
    if (rsh_d[6] !== (e_ge ? xd_sab[6] : xd_sba[6]))
        $fatal(1, "P2I SHFAR MISMATCH: a shift by 64 and more %b, before %b (exponents %04x %04x, an addition %b, state %0d)", rsh_d[6], !rsh_d[6], ea_eff[14:0],
               eb_eff[14:0], xd_add, state);
    if (sh_set && xd_add && xf_ab)  p2i_shf_n[0] <= p2i_shf_n[0] + 1;
    if (sh_set && xd_add && xf_ba)  p2i_shf_n[1] <= p2i_shf_n[1] + 1;
    if (sh_set && !xd_add && xf_oth) p2i_shf_n[2] <= p2i_shf_n[2] + 1;
end
final if ((p2i_shf_n[0] + p2i_shf_n[1] + p2i_shf_n[2]) != 0)
    $display("[fpu_arith] shfar coverage: additions with the first exponent larger by 64 and more %0d, the second one %0d, integers' shifts by 64 and more %0d",
             p2i_shf_n[0], p2i_shf_n[1], p2i_shf_n[2]);
// synthesis translate_on
(* keep *) wire rsh_iny = (state == S_ALIGN) || (xd_add && ((xexp_break_sim == 2'd3) ? (e_ge && !e_eq) : e_ge));
wire [66:0] rsh_in   = rsh_iny ? Y : X;
// synthesis translate_off
wire signed [17:0] p2i_xe_a  = (r_ea == 15'd0) ? 18'sd1 : $signed({ 3'd0, r_ea });
wire signed [17:0] p2i_xe_b  = (r_eb == 18'd0) ? 18'sd1 : $signed(r_eb);
wire               p2i_xe_ge = (p2i_xe_a >= p2i_xe_b);
wire signed [17:0] p2i_xe_ad = p2i_xe_ge ? (p2i_xe_a - p2i_xe_b) : (p2i_xe_b - p2i_xe_a);
wire signed [17:0] p2i_xe_i  = 18'sh403E - p2i_xe_a;
wire signed [17:0] p2i_xe_s  = op_int_r ? (p2i_xe_i + ((sh_break_sim == 2'd2) ? 18'sd1 : 18'sd0)) : p2i_xe_ad;
wire [17:0]        p2i_xe_sd = (p2i_xe_s >= 18'sd68) ? 18'd68 : p2i_xe_s[17:0];
wire [6:0]         p2i_xe_d  = se_set ? p2i_xe_sd[6:0] : r_dist;
longint p2i_xe_n = 0, p2i_xe_z_n = 0, p2i_xe_l_n = 0, p2i_xe_i_n = 0;
always @(posedge clk) if (rst_n && (state != S_IDLE)) begin
    if (se_set && ((ea_eff !== p2i_xe_a) || (eb_eff !== p2i_xe_b)))
        $fatal(1, "P2I XEXP MISMATCH: effective exponents %05x %05x, the fields' %05x %05x", ea_eff, eb_eff, p2i_xe_a, p2i_xe_b);
    if (se_set && ((e_ge !== p2i_xe_ge) || (e_gt !== (p2i_xe_a > p2i_xe_b)) || (e_eq !== (p2i_xe_a == p2i_xe_b))))
        $fatal(1, "P2I XEXP MISMATCH: order %b %b %b of the exponents %05x %05x", e_ge, e_gt, e_eq, p2i_xe_a, p2i_xe_b);
    if (!(se_set && op_int_r && (p2i_xe_a > 18'sh403E)) &&
        ((rsh_d[6] !== p2i_xe_d[6]) || (rsh_d[3:0] !== p2i_xe_d[3:0]) || (!rsh_d[6] && (rsh_d[5:4] !== p2i_xe_d[5:4]))))
        $fatal(1, "P2I XEXP MISMATCH: shift by %02x, it was %02x (state %0d, FIST %b)", rsh_d, p2i_xe_d, state, op_toi);
    if (rsh_iny !== ((state == S_ALIGN) || (se_set && !op_int_r && p2i_xe_ge)))
        $fatal(1, "P2I XEXP MISMATCH: the second operand is shifted %b", rsh_iny);
    if (sh_set && op_add) begin
        p2i_xe_n <= p2i_xe_n + 1;
        if ((r_ea == 15'd0) || (r_eb == 18'd0)) p2i_xe_z_n <= p2i_xe_z_n + 1;
        if (p2i_xe_ad > 18'sd67) p2i_xe_l_n <= p2i_xe_l_n + 1;
    end
    if (sh_set && op_toi) p2i_xe_i_n <= p2i_xe_i_n + 1;
end
final $display("[fpu_arith] xexp coverage: additions %0d, with an exponent of 0 %0d, 68 or more apart %0d, FIST %0d",
               p2i_xe_n, p2i_xe_z_n, p2i_xe_l_n, p2i_xe_i_n);
// synthesis translate_on
wire [66:0] rsh_c    = rsh_d[6]             ? { 64'd0, rsh_in[66:64] } :
                       (rsh_d[5:4] == 2'd3) ? { 48'd0, rsh_in[66:48] } :
                       (rsh_d[5:4] == 2'd2) ? { 32'd0, rsh_in[66:32] } :
                       (rsh_d[5:4] == 2'd1) ? { 16'd0, rsh_in[66:16] } : rsh_in;
wire        rsh_cs   = (r17_break_sim == 3'd4) ? 1'b0 :
                       rsh_d[6]             ? |rsh_in[63:0] :
                       (rsh_d[5:4] == 2'd3) ? |rsh_in[47:0] :
                       (rsh_d[5:4] == 2'd2) ? |rsh_in[31:0] :
                       (rsh_d[5:4] == 2'd1) ? |rsh_in[15:0] : 1'b0;
wire [66:0] rsh_val  = rsh_c >> rsh_d[3:0];
wire [14:0] rsh_low  = 15'h7FFF >> (4'd15 - rsh_d[3:0]);
wire        rsh_stk  = |(rsh_c[14:0] & rsh_low);
wire [66:0] rsh_out  = { rsh_val[66:1], rsh_val[0] | ((rsh_stk | rsh_cs) && !(sh_set && (sh_break_sim == 2'd1))) };

// left shifter toward bit 66 (R17, P2i Lab): 16, 32 or 48 positions when bits 66:51 are zero
// (one per zero 16-bit group from the top), else lzc15(bits 66:52) positions, which leaves the
// leading one at bit 66 (bits 66:52 zero: the one is bit 51, 15 positions)
// P2i Lab (npk, timing only, 2026-12-20): nk_x, the shift by 0 to 15 positions alone, is the value that S_NORM packs: a value that has
// its leading one at bit 66, or a zero, is shifted by nothing. +p2i_npk_break=1 (simulation only, a broken version): not shifted.
// (xynorm: X alone goes through it. A value with its leading one at bit 66 comes out as it went in: no select for it.)
reg  [1:0]  npk_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_npk_break=%d", npk_break_sim)) npk_break_sim = 2'd0;
// synthesis translate_on
wire        lsh_g1   = xl3 && !X[66];
wire        lsh_g2   = lsh_g1 && xl2;
wire        lsh_g3   = lsh_g2 && xz[1];
wire        x_zero   = lsh_g3 && xz[0] && (X[2:0] == 3'd0);
wire [3:0]  lsh_f    = lzc15(X[66:52]);
wire [66:0] nk_x     = X << ((npk_break_sim == 2'd1) ? 4'd0 : lsh_f);
wire [1:0]  lsh_c    = { lsh_g2, lsh_g1 && (!lsh_g2 || lsh_g3) };          // how many groups of 16
reg  [66:0] lsh_out;
always @(*) case (lsh_c)
    2'd0:    lsh_out = nk_x;
    2'd1:    lsh_out = { X[50:0], 16'd0 };
    2'd2:    lsh_out = { X[34:0], 32'd0 };
    default: lsh_out = { X[18:0], 48'd0 };
endcase
// the exponent's share (+p2i_r17_break=3: 16 for a shift of 32)
wire [5:0]  lsh_amt  = ((r17_break_sim == 3'd3) && (lsh_c == 2'd2)) ? 6'd16 : { lsh_c, lsh_f & {4{!lsh_g1}} };
wire        st_lsh   = (state == S_NORM) || (state == S_NORMA) || (state == S_NORMB);

// P2i Lab (exone, space only, 2026-12-23): THE EXPONENTS. se_sum adds an exponent, the second operand's (or the modulus's) and a constant:
// S_SETUP's sums, the root's (e + 3FFFh) / 2 for S_SQRTSET as well (the same as ((e - 3FFFh) >>> 1) + 3FFFh), FXTRACT's e - 3FFFh in
// S_NORM, D = the operand's - the modulus's in S_PREMSET, the wrap by 6000h in S_RND2. stp adds a shift's distance or 1 to r_exp: the
// quotient's -1 waits for S_DIV's first clock (r_dm1; nothing reads r_exp in S_DIV); in S_RND2 it gives r_exp - 2, the complement of the
// distance 1 - r_exp. FPREM keeps the operand's exponent in r_exp and the modulus's in r_eb (r_exp was their difference): S_PREMSET takes
// the modulus's, or r_exp - N for a partial remainder. sc_leg: FSCALE's sum, or the second operand's exponent alone; its factor comes
// late (a shifter), so that it does not pass through se_sum, which FPREM's distance and S_RND2 stand behind.
// Broken versions: +p2i_x87sp_break=1, the quotient's -1 is lost; 2, D = -1 is taken as a distance of 63; 3, the root's constant is 1 less.
wire        se_az  = (se_set && (op_fi || op_ff)) || ((state == S_RND2) && op_rnd);         // a constant alone
wire [17:0] se_a   = se_az ? 18'd0 : se_set ? ea_eff : r_cy ? r_expp : r_exp;
wire        se_eb  = (se_set && (op_mul || op_div)) || (state == S_PREMSET);
wire        se_neg = (se_set && op_div) || (state == S_PREMSET);
wire [17:0] se_b   = (eb_eff & {18{se_eb}}) ^ {18{se_neg}};
wire        k_root = (se_set && op_sqrt && X[66]) || (state == S_SQRTSET);
wire        k_up   = (state == S_RND2) && !op_rnd && rd_tiny;
wire        k_dn   = (state == S_RND2) && !op_rnd && !rd_tiny && !op_prem;
wire [17:0] se_k   = ({18{se_az && !op_ff}} & 18'h0403E) |                       // an integer
                     ({18{se_set && op_ff}} & ((r_op[0] || (sp_brk == 6'd6)) ? 18'h03C01 : 18'h03F81)) |         // a denormal m64, m32 (fromd)
                     ({18{se_set && op_mul}} & 18'h3C002) |                      // - 3FFEh
                     ({18{se_set && op_div}} & 18'h04000) |                      // + 3FFFh, and 1 for the complement
                     ({18{k_root}} & ((sp_brk == 6'd3) ? 18'h03FFE : 18'h03FFF)) |
                     ({18{se_set && op_tof}} & (r_op[0] ? 18'h3C400 : 18'h3C080)) |          // - 3C00h, - 3F80h
                     ({18{state == S_NORM}} & 18'h3C001) |                       // - 3FFFh
                     ({18{k_up}} & 18'h06000) | ({18{k_dn}} & 18'h3A000) |
                     { 17'd0, state == S_PREMSET };
wire [17:0] se_sum = se_a + se_b + se_k;
wire        sc_neg = op_sc && r_sb;
wire [17:0] sc_leg = (ea_eff & {18{op_sc}}) + ((op_sc ? { 1'b0, sc_mag } : eb_eff) ^ {18{sc_neg}}) + { 17'd0, sc_neg };
// S_RND2: still too small behind the wrap (FSCALE: the exponent + 6000h is 0 or less), still too large (- 6000h: 7FFFh or more). The exponent
// itself tells it, no gate behind the sum
wire        se_le0 = se_a[17] && ((se_a[16:13] < 4'hD) || ((se_a[16:13] == 4'hD) && (se_a[12:0] == 13'd0)));
wire        se_gtm = !se_a[17] && (se_a[16] || (se_a[15:13] == 3'd7) || ((se_a[15:13] == 3'd6) && (&se_a[12:0])));
// FPREM: the quotient bits of this pass, less one: D, or N = 32 + (D mod 32) for D of 64 and more (S_PREMSET; D not negative)
wire        pm_ge64 = (se_sum[16:6] != 11'd0);
wire        pm_m1   = (se_sum == 18'h3FFFF);
wire [5:0]  pm_n    = { se_sum[5] || pm_ge64, se_sum[4:0] };
wire        st_div  = (state == S_NORMB) && op_div;
wire        st_neg  = !((state == S_ADD) || st_div);
wire        st_cin  = !((state == S_MUL_END) || (state == S_M27) || (state == S_DIV) || (state == S_RND2) || st_div);
wire [5:0]  st_amt  = (lsh_amt & {6{st_lsh}}) | ({ 1'b1, se_sum[4:0] } & {6{state == S_PREMSET}}) | { 5'd0, state == S_RND2 };
wire [17:0] st_a    = ((state == S_NORMB) && op_prem) ? eb_eff : r_exp;
wire [17:0] stp     = st_a + { {12{st_neg}}, st_amt ^ {6{st_neg}} } + { 17'd0, st_cin };
// S_RND2: the distance 1 - r_exp of a tiny result, at most 68
wire [16:0] dn_d    = ~stp[16:0];
wire [6:0]  dn_dist = { dn_d[16:6] != 11'd0, dn_d[5:4], ((dn_d[16:7] != 10'd0) || (dn_d[6] && (dn_d[5:2] != 4'd0))) ? 4'd4 : dn_d[3:0] };

// multiplier: significand x 16 bits of the multiplier, as three DSP products. The multiplier's
// significand Y[66:3] is read in chunks of 16 bits, chunk k = Y[16k+18:16k+3] (the guard bits
// Y[2:0] are zero and not read). Low chunks that are zero add nothing (the accumulator starts at
// 0 and stays 0, nothing reaches the sticky bit): the passes start at the lowest non-zero chunk
// mul_k0 (Y is normal on entering S_MUL: chunk 3 holds its integer bit)
wire [1:0]  mul_k0    = kb_r;                                 // (zshr: read in S_SETUP and S_NORMA: Y is the operand of the start)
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
wire        m27_ok  = r_fast && !m27_off_sim && xz[0] && xz[1] && (X[39:35] == 5'd0) && kb_r[1] && (Y[39:35] == 5'd0);     // (zshr)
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
wire [1:0]  mx_k0    = kzf(xz);                                // (zshr)
wire        mul_swap = r_fast && !mswap_off_sim && !m27_ok && (mx_k0 > mul_k0);
// R28 (P2i Lab, mul1, the Fast core, 2026-12-12): the products of the multiplier's first chunk in
// S_SETUP, one cycle less for every product through S_MUL. The start cycle loads the DSP input
// registers from the operands as S_SETUP would choose them (ms_*: R27's swap and the first chunk,
// from the inputs ma / mb, which X and Y take in that cycle: the same choice as mul_swap's whenever
// the product does not take S_M27); S_SETUP registers the products of that chunk (p0_r..p2_r), loads
// the next one and goes to S_MUL at count k0 + 1 with mul_v set (S_MUL's first cycle accumulates
// them), or to S_MUL_END for a multiplier of one chunk (k0 = 3). The start's load is harmless for
// every other operation: S_SETUP (R28 off), S_NORMA and S_NORMB load mul_a and chunk_r again before
// S_MUL. +p2i_mul1_off (simulation):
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
wire [1:0]  ms_kx    = kzf({ ma[47:32] == 16'd0, ma[31:16] == 16'd0, ma[15:0] == 16'd0 });      // (zshr)
wire [1:0]  ms_ky    = kzf({ mb[47:32] == 16'd0, mb[31:16] == 16'd0, mb[15:0] == 16'd0 });
`endif
// synthesis translate_off
// P2I ZSHR: the former tests, in every clock (Y's count: in the clock that reads it)
wire [1:0]  p2i_zx_k = (X[50:3] == 48'd0) ? 2'd3 : (X[34:3] == 32'd0) ? 2'd2 : (X[18:3] == 16'd0) ? 2'd1 : 2'd0;
wire [1:0]  p2i_zy_k = (Y[50:3] == 48'd0) ? 2'd3 : (Y[34:3] == 32'd0) ? 2'd2 : (Y[18:3] == 16'd0) ? 2'd1 : 2'd0;
int         p2i_zs_n = 0;
always @(posedge clk) if (rst_n) begin
    if ({ lsh_g1, lsh_g2, lsh_g3, x_zero, ti_l, ti_m, ti_h, mx_k0 } !==
        { X[66:51] == 16'd0, X[66:35] == 32'd0, X[66:19] == 48'd0, X == 67'd0, X[17:3] == 15'd0, X[33:19] == 15'd0, X[65:35] == 31'd0, p2i_zx_k })
        $fatal(1, "P2I ZSHR MISMATCH: X %h: %b %b %b %b, %b %b %b, %0d zero chunks, before %0d", X, lsh_g1, lsh_g2, lsh_g3, x_zero, ti_l, ti_m, ti_h, mx_k0, p2i_zx_k);
    if (((state == S_SETUP) || (state == S_NORMA)) && op_mul) begin
        p2i_zs_n <= p2i_zs_n + 1;
        if ((mul_k0 !== p2i_zy_k) || (m27_ok !== (r_fast && !m27_off_sim && (X[39:3] == 37'd0) && (Y[39:3] == 37'd0))))
            $fatal(1, "P2I ZSHR MISMATCH: %0d zero chunks counted at the start, Y %h has %0d (27 bits: %b)", mul_k0, Y, p2i_zy_k, m27_ok);
    end
end
final $display("[z486] zshr coverage: %0d products with the count of their start", p2i_zs_n);
// synthesis translate_on
`ifdef P2I_CORE_FAST
// P2i Lab (mulop, timing only, 2026-12-24; see fpu_core): what R27 (the operand with more zero chunks is the multiplier) and R28 (its first chunk
// that is not zero) load at a start: each source's chunk from what the source says of itself (mo_ch), then one gate for the source; whether x has
// more zero chunks at its low end than y is one gate of six bits (mo_gt), for each pair of sources that can meet, and the exchange stands once for each
// of the two registers. Check "P2I MULOP": the former choice from a and b, at every start of a multiplication. +p2i_mulop_break=N (simulation only,
// broken versions for it): 1, the bus's chunk is port 1's; 2, port 1's word is not taken as the first operand; 3, the multiplicand is not exchanged.
reg  [1:0]  mulop_break_sim = 2'd0;
function [15:0] mo_ch; input [63:0] m; input [2:0] z;
    mo_ch = (z[1] && z[0]) ? (z[2] ? m[63:48] : m[47:32]) : (z[0] ? m[31:16] : m[15:0]);
endfunction
function mo_gt; input [2:0] x; input [2:0] y;
    mo_gt = (x[0] && !y[0]) || ((&x[1:0]) && !(&y[1:0])) || ((&x) && !(&y));
endfunction
wire        mo_gql   = mo_gt(mo_zp, mo_zl);                    // port 1's word and the bus
wire        mo_gsq   = mo_gt(mo_zs, mo_zp);                    // ST(0)'s register and port 1's word
wire        mo_gsl   = mo_gt(mo_zs, mo_zl);                    // ST(0)'s register and the bus
(* keep *) wire mo_xa = !mswap_off_sim && !mul1_nosw_sim && (mo_q ? mo_gql : mo_r ? mo_gsq : mo_gsl) && (mulop_break_sim != 2'd3);
(* keep *) wire mo_xc = !mswap_off_sim && !mul1_nosw_sim && (mo_q ? mo_gql : mo_r ? mo_gsq : mo_gsl);
wire        mo_q1    = mo_q && (mulop_break_sim != 2'd2);
wire [15:0] mo_cs    = mo_ch(mo_s, mo_zs);
wire [15:0] mo_cp    = mo_ch(mo_p, mo_zp);
wire [15:0] mo_cl    = mo_ch(mo_l, (mulop_break_sim == 2'd1) ? mo_zp : mo_zl);
wire [63:0] mo_a     = mo_xa ? (mo_r ? mo_p : mo_l) : (mo_q1 ? mo_p : mo_s);
wire [15:0] mo_c     = mo_xc ? (mo_q1 ? mo_cp : mo_cs) : (mo_r ? mo_cp : mo_cl);
// synthesis translate_off
initial if (!$value$plusargs("p2i_mulop_break=%d", mulop_break_sim)) mulop_break_sim = 2'd0;
wire        ms_swap  = fast && !mswap_off_sim && !mul1_nosw_sim && (ms_kx > ms_ky);
wire [15:0] ms_cx    = (ms_kx == 2'd0) ? ma[15:0] : (ms_kx == 2'd1) ? ma[31:16] :
                       (ms_kx == 2'd2) ? ma[47:32] : ma[63:48];
wire [15:0] ms_cy    = (ms_ky == 2'd0) ? mb[15:0] : (ms_ky == 2'd1) ? mb[31:16] :
                       (ms_ky == 2'd2) ? mb[47:32] : mb[63:48];
integer     mulop_n = 0, mulop_x = 0, mulop_s = 0;
always @(posedge clk)
    if (rst_n && start && fast && (op == OP_MUL)) begin
        mulop_n <= mulop_n + 1;
        if (ms_swap) mulop_x <= mulop_x + 1;
        if (!mo_q) mulop_s <= mulop_s + 1;
        if ({ mo_a, mo_c } !== { ms_swap ? mb : ma, ms_swap ? ms_cx : ms_cy })
            $fatal(1, "P2I MULOP MISMATCH: %h x %h (port 1 first %b second %b): multiplicand %h chunk %h, before %h %h", ma, mb, mo_q, mo_r, mo_a, mo_c,
                   ms_swap ? mb : ma, ms_swap ? ms_cx : ms_cy);
    end
final $display("[fpu_arith] mulop coverage: %0d multiplications started, %0d of them exchanged, %0d with the first operand from ST(0)'s register", mulop_n, mulop_x,
               mulop_s);
// synthesis translate_on
`else
wire        ms_swap  = fast && !mswap_off_sim && !mul1_nosw_sim && (ms_kx > ms_ky);
wire [15:0] ms_cx    = (ms_kx == 2'd0) ? ma[15:0] : (ms_kx == 2'd1) ? ma[31:16] :
                       (ms_kx == 2'd2) ? ma[47:32] : ma[63:48];
wire [15:0] ms_cy    = (ms_ky == 2'd0) ? mb[15:0] : (ms_ky == 2'd1) ? mb[31:16] :
                       (ms_ky == 2'd2) ? mb[47:32] : mb[63:48];
`endif
wire        mul1_on  = r_fast && !mul1_off_sim;
// P2i Lab (ychunk, space only, 2026-12-23): the chunk of Y and the chunk of X that chunk_r may take, a multiplexer each (there were two each): Y's
// next one in S_MUL; in S_SETUP the one behind the first with R28, else the first; X's likewise (R27's swap, and S_NORMB, where the
// multiplier stands in X). +p2i_x87sp_break=4 (a broken version): S_MUL loads the chunk of the count, not the next one.
wire        mk1      = se_set && mul1_on && !mul1_break_sim;
wire [1:0]  cy_i     = (state == S_MUL) ? count[1:0] + { 1'b0, sp_brk != 6'd4 } : mul_k0 + { 1'b0, mk1 };
wire [15:0] cy_c     = (cy_i == 2'd0) ? Y[18:3] : (cy_i == 2'd1) ? Y[34:19] : (cy_i == 2'd2) ? Y[50:35] : Y[66:51];
wire [1:0]  cx_i     = mx_k0 + { 1'b0, mk1 };
wire [15:0] cx_c     = (cx_i == 2'd0) ? X[18:3] : (cx_i == 2'd1) ? X[34:19] : (cx_i == 2'd2) ? X[50:35] : X[66:51];
wire        c_ofx    = (state == S_NORMB) || (se_set && mul_swap);
wire [1:0]  c_k0     = c_ofx ? mx_k0 : mul_k0;             // the first pass
wire        mul_go   = op_mul && X[66] && Y[66];           // S_SETUP: both significands normal, the multiplier starts at once
always @(posedge clk) if (r_fast) p27_r <= mul_p27;

// R16 (P2i Lab): the compare in S_SETUP, from the operand classes, the exponent order and the significand compare of the adder
wire s_cun = ca_nan || cb_nan;
wire s_age = e_gt || (e_eq && add_r[68]);
wire s_meq = e_eq && add_z;
wire s_eq  = !s_cun && ((ca_zero && cb_zero) || ((r_sign == r_sb) && s_meq));
wire s_lt  = !s_cun && !s_eq && ((r_sign != r_sb) ? r_sign : (r_sign ? s_age : !s_age));
wire s_cie = (r_op == OP_CMP) ? s_cun : (ca_snan || cb_snan);
wire s_cde = (ca_den || cb_den || r_dein) && !s_cun;
// two NaNs of the same kind: the larger significand, then the sign rule of SoftFloat
wire nan_pick_b = !r_cge || (r_caz && (r_sign || !r_sb));

// a normalization ends: add/sub, FSCALE and FPREM go on to the rounding (FPREM: exact, but
// a tiny remainder is denormalized there), the exact conversions are packed
wire norm_round = op_add || op_sc || op_prem;
// S_NORM's last clock: an exact value with its leading one at bit 66, now or behind this clock's shift (R17; FXTRACT waits for it there), or
// an exact zero
wire norm_end   = x_zero || (!lsh_g1 && !norm_round && (!op_xt || X[66]));

// P2i Lab (qins, sqpre, space only, 2026-12-23): a step's quotient or root bit goes into Q at its final place, bit 40 at 24 bits of precision
// (25 steps), bit 11 at 53 (54 steps), bit 0 at 64: S_DIV_END and S_SQRT_END take Q as it is (five alignments stood in front of X). For a
// root the remainder has the same scale. R holds 4 x remainder + the next two radicand bits, from X, which stands still: step k's next
// pair is X[65-2k:64-2k], or one place lower for an even biased exponent (the radicand is twice the significand then). The place is empty
// until its bit comes. +p2i_x87sp_break=5 (a broken version): the pair of an even exponent is not one place lower; 11: a quotient's bit
// at 53 bits goes in one place too high.
wire        dv_q   = add_r[68];
wire [67:0] dv_rs  = dv_q ? add_r[67:0] : R;
wire [31:0] sq_x2  = { X[65], X[63], X[61], X[59], X[57], X[55], X[53], X[51], X[49], X[47], X[45], X[43], X[41], X[39], X[37], X[35],
                       X[33], X[31], X[29], X[27], X[25], X[23], X[21], X[19], X[17], X[15], X[13], X[11], X[9], X[7], X[5], X[3] };
wire [31:0] sq_x1  = { X[64], X[62], X[60], X[58], X[56], X[54], X[52], X[50], X[48], X[46], X[44], X[42], X[40], X[38], X[36], X[34],
                       X[32], X[30], X[28], X[26], X[24], X[22], X[20], X[18], X[16], X[14], X[12], X[10], X[8], X[6], X[4], 1'b0 };
wire        sq_odd = r_sqo || (sp_brk == 6'd5);
wire [4:0]  sq_i1  = ~count[4:0];                                          // 31 - k
wire [4:0]  sq_i2  = sq_i1 - { 4'd0, !sq_odd };
wire        sq_in  = (count[6:5] == 2'd0);
wire        sq_b1  = sq_in && sq_x1[sq_i1];                                // X[64 - 2k]
wire        sq_b2  = sq_in && sq_x2[sq_i2] && (sq_odd || (count[4:0] != 5'd31));       // X[65 - 2k], or X[63 - 2k]
wire        sq_par = se_set ? ea_eff[0] : r_exp[0];                        // S_SETUP, S_SQRTSET: an odd biased exponent
wire [1:0]  sq_pr  = (state == S_SQRT) ? (sq_odd ? { sq_b2, sq_b1 } : { sq_b1, sq_b2 })
                                       : { !sq_par, sq_par || X[65] };     // the first pair: X[66] is 1
wire [67:0] sq_ins = { 26'd0, sq_pr & {2{r11_24}}, 27'd0, sq_pr & {2{r11_53}}, 9'd0, sq_pr & {2{r11_64}} };
wire [64:0] dv_ins = (sp_brk == 6'd11) ? { 24'd0, r11_24, 27'd0, r11_53, 11'd0, r11_64 } & {65{dv_q}}
                                       : { 24'd0, r11_24 && dv_q, 28'd0, r11_53 && dv_q, 10'd0, r11_64 && dv_q };

// S_NORM's packed value (m80 always: a conversion to m32 or m64 never goes through it): the exponent behind the shift, 3FFFh for FXTRACT,
// 0 for a zero; same signs keep the sign (-0 + -0 = -0); an exact cancellation gives +0, or -0 when rounding down
wire        pk_s    = x_zero ? ((r17_break_sim == 3'd5) ? 1'b0 : r_sub ? (r_rc == 2'd1) : r_sign) : r_sign;
wire [14:0] pk_e    = x_zero ? 15'd0 : op_xt ? 15'h3FFF : stp[14:0] + ((r17_break_sim == 3'd1) ? 15'd1 : 15'd0);

//------------------------------------------------------------------------------ control

// P2i Lab (xsum, space only, 2026-12-23): the working registers' sources, coded: X takes the sum of one of { the operand, Y, the left shifter,
// the right shifter }, one of { nothing, the rounded value, the quotient or root, R / 2 }, and the adder's or a product's value, one place
// lower with its lowest bits joined when its bit 67 is set (S_ADD's carry, a product of 2 and more); then two constant bits.
always @(posedge clk) begin : unit
    reg        xe, xa, xk1, xkq;          // X: a new value; the first group counts; the integer bit; the quiet bit (alone too)
    reg        x_back, x_max;             // S_RND2: X takes the unrounded value back; all ones above the rounding bits
    reg [1:0]  xs, xt, xv;
    reg [66:0] xm, xn;
    reg [67:0] xw;
    reg        ye, yl, re, ee, r_new;          // (xsnorm) yl: ye in the states that shift left
    reg [1:0]  ys, rs, es;
    xe = 1'b0; xa = 1'b0; xk1 = 1'b0; xkq = 1'b0; x_back = 1'b0; x_max = 1'b0;
    ye = 1'b0; ee = 1'b0; yl = 1'b0;
    r_cy  <= (state == S_RND1) && rnd_cy;
    r_in2 <= 1'b0;
    r_dm1 <= ((se_set && op_div) || (state == S_DIVSET)) && !add_r[68];
    if (!rst_n) begin
        state <= S_IDLE;
        busy  <= 1'b0;
        done  <= 1'b0;
        { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= 7'd0;
        f_q   <= 5'd0;
        zexp  <= 16'd0;
    end else begin
        done  <= 1'b0;
        if (state != S_IDLE)
            f_q <= { r_qv, r_c2, Q[2:0] } & {5{op_prem}};          // (deadst: read at the end of an FPREM only)
        case (state)
        S_IDLE: begin
            // register the operands and their classes
            // P2i Lab (idleload, timing only, 2026-12-17): in every idle clock, so that no operand bit waits for the start
            // (the last thing to be known: the instruction's class, the stack's empty bits): nothing reads these registers
            // while the unit is idle, and the start's clock loads what it always did. busy and the state wait for it.
            // (FPTAN's modulus is loaded in S_SETUP, 2026-12-23: the operation's code no longer stands in front of these registers)
            r_op     <= op;
            op_toi_r <= (op == OP_TOI16) || (op == OP_TOI32) || ((op[3:0] == 4'd8) && !optoi_break_sim);    // P2i Lab (optoi); OP_TOI64, OP_TOIU
            op_int_r <= (op == OP_TOI16) || (op == OP_TOI32) || (op[3:0] == 4'd8) || (op == OP_RNDINT);
            r_rc     <= rc;
            r_pc     <= pc;
            r_om     <= om;
            r_um     <= um;
            r_sign   <= sa;
            r_sb     <= sb;
            r_ea     <= ea;
            r_eb     <= { 3'd0, eb };
            r_ea_b0  <= ea[0] || (ea == 15'd0);            // P2i Lab (xexp)
            r_eb_b0  <= eb[0] || (eb == 15'd0);
            xe       = 1'b1;                               // X: ma, Y: mb (below)
            xa       = 1'b1;
            ye       = 1'b1;
            ca_emax  <= (ea == 15'h7FFF);                  // P2i Lab (xcls)
            ca_ezero <= (ea == 15'd0);
            // P2i Lab (x87pre, timing only, 2026-12-17): bits 47:0 are zero when three chunks are (ksel's count, made
            // beside the operands' selects); not told for a conversion's input, whose class nobody reads
            ca_z0    <= (ms_kx == 2'd3);                   // (zshr: the 486 core too)
            ca_z1    <= (ma[61:48] == 14'd0) || (xcls_break_sim == 2'd1);
            ca_m62   <= ma[62];
            ca_m63   <= ma[63];
            cb_emax  <= (eb == 15'h7FFF);
            cb_ezero <= (eb == 15'd0);
            kb_r     <= { ms_ky[1], ms_ky[0] && (ms_ky[1] || (sp_brk != 6'd34)) };       // (zshr)
            cb_z0    <= (ms_ky == 2'd3);
            cb_z1    <= (mb[61:48] == 14'd0) || (xcls_break_sim == 2'd1);
            cb_m62   <= mb[62];
            cb_m63   <= mb[63];
            r_dein   <= de_in;                             // (r_de: the next state, s_de)
            r_fast   <= fast;
            // R28 (mul1): the DSP input registers as S_SETUP will choose them (a multiplication;
            // harmless for the other operations); not at the 486 settings
            if (fast) begin
`ifdef P2I_CORE_FAST
                mul_a   <= mo_a;                           // (mulop)
                chunk_r <= mo_c;
`else
                mul_a   <= ms_swap ? mb : ma;
                chunk_r <= ms_swap ? ms_cx : ms_cy;
`endif
            end
`ifdef P2I_CORE_FAST
            // R25 (rnd1m): add, sub, mul, div, sqrt may finish in S_RND1
            r_rmgo   <= fast && !rm_off_sim && (op <= OP_SQRT);
`endif
            if (start) begin
                busy  <= 1'b1;
                state <= S_SETUP;
            end
        end

        S_SETUP: begin
            r_de    <= s_de && !op_tof;                    // P2i Lab (xcls) (FST m32 / m64: no DE)
            if (op_int_r || op_sc || op_prem) r_pc <= 2'd3;                    // rounded to 64 bits: PC does not apply
            if (op_tof)                       r_pc <= { r_op[0], 1'b0 };       // to the format's own precision
            r_den   <= 1'b0;
            r_sub   <= op_add && (r_sign != sb_eff);
            r_c2    <= 1'b0;
            r_qv    <= 1'b0;
            { r_ek, r_e1, r_ex } <= 3'b000;
            r_dist  <= rsh_d;                              // (exone: S_ALIGN's or S_DEN's distance)
            r_sqo   <= sq_par;
            ee      = 1'b1;                                // (se_sum; an addition: the larger exponent)
            // the multiplier. R28 (mul1): the products of the first chunk (mul_a and chunk_r, loaded on the start
            // cycle) and the next chunk of the multiplier, for every operation: only a
            // multiplication through R28's way below reads them (S_NORMA, S_NORMB and S_M27
            // do not; +p2i_mul1_break: the first chunk kept)
            acc     <= 80'd0;
            mul_stk <= 1'b0;
            mul_v   <= mul1_on && !m27_ok && mul_go;
            if (mul1_on) begin
                p0_r    <= mul_p0;
                p1_r    <= mul_p1;
                p2_r    <= mul_p2;
            end else
                mul_a   <= mul_swap ? Y[66:3] : X[66:3];
            chunk_r <= mul_swap ? cx_c : cy_c;
            count   <= op_mul ? { 5'd0, c_k0 } + { 6'd0, mul1_on && !m27_ok } : 7'd0;
            // the adder compares the significands (compare, two NaNs; a division's first step)
            r_cge   <= add_r[68];
            r_caz   <= add_z;
            if (op_tred) begin
                // the modulus: the 486's pi/2 on 66 bits, in bits 66:1 of Y (below)
                r_eb    <= 18'h03FFF;
                r_eb_b0 <= 1'b1;                           // (xexp)
                ye      = 1'b1;
            end
            // flags of the results decided here (S_OUT sends them with done)
            { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= 7'd0;
            if (op_fi) begin
                // FILD: exact
                r_sign <= X[66];
                r_de   <= 1'b0;
                state  <= X[66] ? S_NEG : S_NORM;
            end else if (op_ff) begin
                // P2i Lab (fromd, space only, 2026-12-23): FLD m32 / m64, or an arithmetic operand from memory: a denormal only. fpu_core
                // converts every other one by itself (f_cv, since R15) and starts this unit for f_cv[81] alone: DE, no NaN, no infinity,
                // no normal number, no zero. The operand comes with its fraction in place, below a clear integer bit. Its class, taken
                // from the memory operand on another way (x87pre's fm), the exponent's two adders and X's selects for the other kinds are
                // gone. Check "P2I FROMD" in fpu_core. +p2i_x87sp_break=6 (a broken version): an m32's exponent is an m64's.
                r_de   <= 1'b1;
                state  <= S_NORM;
            end else if (op_cmp) begin
                // R16 (P2i Lab): the compare on the values of this cycle (s_*; z below)
                f_ie <= unsup || s_cie;
                f_de <= !unsup && s_cde;
                if (unsup) state <= S_CMP;
                else begin
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= S_IDLE;
                end
            end else if (op_toi) begin
                // FIST: NaN, infinity and |a| >= 2^64 are invalid; no DE
                if (unsup || ca_nan || ca_inf || ei_gt) begin
                    f_ie  <= 1'b1;
                    state <= S_TOINT2;
                end else begin
                    // integer rounding: shift right by 403Eh - exponent, then round at bit 3
                    xe = sh_set; xa = 1'b1;                // R23: S_DEN's shift here
                    state  <= (ei_eq || sh_set) ? S_RND1 : S_DEN;
                end
            end else if (unsup || (cl_inv && !nan_case)) begin
                // an operand of unsupported format, or no result: invalid, the default NaN
                f_ie   <= 1'b1;
                r_sign <= 1'b1;
                xe = 1'b1; xk1 = 1'b1; xkq = 1'b1;
                { r_ek, r_e1 } <= 2'b11;
                state  <= S_OUT;
            end else if (nan_case) begin
                f_ie   <= nan_inv;
                { r_ek, r_e1 } <= 2'b11;
                xkq = 1'b1;                                // (S_NAN sets it again)
                if (nan_cmp) state <= S_NAN;
                else begin
                    r_sign <= nan_b ? r_sb : r_sign;
                    xe = nan_b; xa = 1'b1;
                    state  <= S_OUT;
                end
            end else begin
                // the sign: an addition's operand with the larger exponent (an infinity has it); a negative difference is negated in S_ADDNEG
                if (op_add) r_sign <= e_ge ? r_sign : sb_eff;
                if (op_mul || op_div) r_sign <= sign_xor;
                r_qv <= op_prem;
                // P2i Lab (xsnorm, timing only, both cores, 2026-12-29): Y's enable here. That a result is the first operand itself (cl_opd: the exponent of an
                // FRNDINT or an FPREM, a subtraction and a compare) stood in front of it, though no addition and no multiplication ends so; and X's choice looked
                // at Y's enable in every state, though it matters only where the left shifter works (yl). Check "P2I XSNORM": the former enable and choice.
                if (!cl_inf && !cl_zero) begin
                    if (op_add) ye = sh_set || !e_ge;                    // R23: S_ALIGN's shift here
                    if (op_mul && mul_go) ye = mul_swap && !mswap_break_sim;
                end
                if (cl_inf || cl_zero || cl_opd) begin
                    // (P2i Lab, prempd: FPREM of a pseudo-denormal, exponent field 0 with the integer bit set, gives it with exponent 1:
                    // no 486 instruction generates one)
                    f_ze <= cl_dz || (op_xt && ca_zero);   // (FXTRACT of a zero: its exponent part is -inf)
                    f_de <= s_de && !cl_dz;
                    xe = !cl_opd; xk1 = cl_inf;
                    r_ek <= !cl_opd || (ca_ezero && !(X[66] && !prempd_off_sim));
                    r_e1 <= cl_inf;
                    state <= S_OUT;
                end else
                    case (r_op)
                    OP_ADD, OP_SUB: begin
                        // ordered by exponent
                        xe = !e_ge; xa = 1'b1;
                        state  <= (e_eq || sh_set) ? S_ADD : S_ALIGN;
                    end
                    OP_MUL: if (mul_go) begin
                        // both significands normal: the multiplier starts at once (as from
                        // S_NORMA, which would change nothing); R27: the operands swapped
                        // when X has more low zero chunks
                        // R28: S_SETUP's first lines registered the products of the first
                        // chunk and loaded the next one; a multiplier of one chunk goes on
                        // to S_MUL_END; R22: S_M27
                        state <= m27_ok ? S_M27 : (mul1_on && (c_k0 == 2'd3)) ? S_MUL_END : S_MUL;
// synthesis translate_off
                        if (mul1_on && !m27_ok) begin
                            p2i_mul1_n <= p2i_mul1_n + 1;
                            if ((mul_a != (mul_swap ? Y[66:3] : X[66:3])) ||
                                (chunk_r != 16'((mul_swap ? X[66:3] : Y[66:3]) >> { c_k0, 4'd0 })))
                                $display("P2I R28-CHECK: the start cycle loaded mul_a %h chunk %h, S_SETUP chooses %h, chunk %0d of %h",
                                         mul_a, chunk_r, mul_swap ? Y[66:3] : X[66:3], c_k0, mul_swap ? X[66:3] : Y[66:3]);
                        end
                        p2i_mswap_mul <= p2i_mswap_mul + 1;
                        if (mul_swap) p2i_mswap_n <= p2i_mswap_n + 1;
                        if (m27_ok) p2i_mswap_m27 <= p2i_mswap_m27 + 1;
// synthesis translate_on
                    end else state <= S_NORMA;
                    // both significands normal: the setup of S_DIVSET at once (add_r[68] is
                    // X >= Y here as there); quotient in [1, 2): 2 x dividend when the
                    // dividend is the smaller (R; the exponent's -1: r_dm1)
                    OP_DIV:    state <= (X[66] && Y[66]) ? S_DIV : S_NORMA;
                    // normal significand: the setup of S_SQRTSET at once. Root exponent
                    // ((e - 3FFFh) >>> 1) + 3FFFh = (e + 3FFFh) >>> 1 for the biased e; the
                    // radicand is sig for an odd e (even true exponent), else 2 x sig
                    OP_SQRT:   state <= X[66] ? S_SQRT : S_NORMA;
                    // a x 2^trunc(b), one rounding to 64 bits; also for a factor 0 (a real x87): a
                    // pseudo-denormal is normalized, a denormal with UE unmasked is wrapped
                    OP_SCALE:  state <= S_NORM;
                    // both normalized first: a's exponent in r_exp, the modulus's in r_eb
                    OP_PREM, OP_PREM1, OP_TRED: state <= S_NORMA;
                    // the normalized significand with exponent 3FFFh (S_NORM)
                    OP_XTRACT: state <= S_NORM;
                    // FST m32 / m64
                    OP_TOF32, OP_TOF64: state <= S_RND1;
                    // OP_RNDINT: integer rounding as FIST, then normalization (from the exponent 403Eh: S_RND2)
                    default:   state <= S_DEN;
                    endcase
            end
        end

        S_ALIGN: begin
            // shift the operand with the smaller exponent right, sticky into bit 0
            ye = 1'b1;
            state <= S_ADD;
        end

        S_ADD: begin
            // same exponents, second magnitude larger: negative difference
            // R16 (P2i Lab): S_NORM's work for a carry out, here: shift right by one, sticky
            // into bit 0 (xw below), then the rounding
            xe = 1'b1;
            if (r_sub && !add_r[68]) state <= S_ADDNEG;
            else if (add_r[67] || add_r[66]) state <= S_RND1;       // normal: S_NORM's next state
            else state <= S_NORM;
        end

        S_ADDNEG: begin
            xe = 1'b1;
            r_sign <= !r_sign;
            state  <= S_NORM;
        end

        S_NORM: begin
            // the left shift and its share of the exponent (nothing for a value with its leading one at bit 66)
            xe = 1'b1; xa = 1'b1;
            ee = 1'b1;
            if (op_xt) zexp <= se_sum[15:0];                       // the true exponent (exone: in every clock, right in the last one)
            if (norm_end) begin
                // an exact conversion, or an exact zero: packed at once (R17: z below)
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 4'd0, op_rnd && r_rnz, r_de, op_rnd && r_c1r };
                busy  <= 1'b0;
                done  <= 1'b1;
                state <= S_IDLE;
            end else if (!lsh_g1 && norm_round) state <= S_RND1;
        end

        S_NORMA: begin
            // P2i Lab (xynorm, space only, 2026-12-23): X is normalized; then, when the second operand is a denormal, the two change places and
            // S_NORMB normalizes that one here, in X, as it did in Y, in the same number of clocks, and changes them back in its last
            // clock. The left shifter took X or Y (a gate a bit in front of S_NORM's longest way), and Y had the shifter as a source.
            // +p2i_x87sp_break=7 (a broken version): S_NORMB leaves them exchanged.
            xe = 1'b1; xa = 1'b1;
            ee = 1'b1;
            mul_a   <= X[66:3];                            // the first operand (read once it is normal)
            chunk_r <= cy_c;
            if (op_mul) count <= { 5'd0, c_k0 };
            if (X[66]) begin
                if (op_sqrt) state <= S_SQRTSET;
                else if (!Y[66]) begin
                    ye = 1'b1; yl = 1'b1;
                    state  <= S_NORMB;
                end else state <= op_mul ? S_MUL : op_prem ? S_PREMSET : S_DIVSET;
            end
        end

        S_NORMB: begin
            // the divisor's exponent is subtracted (FPREM: the modulus's own exponent, r_eb)
            xe = 1'b1; xa = 1'b1;
            ee = !op_prem;
            if (op_prem) begin
                r_eb    <= stp;
                r_eb_b0 <= stp[0];
            end
            chunk_r <= cx_c;
            if (op_mul) count <= { 5'd0, c_k0 };
            if (X[66]) begin
                ye = (sp_brk != 6'd7); yl = ye;
                state <= op_mul ? S_MUL : op_prem ? S_PREMSET : S_DIVSET;
            end
        end

        S_MUL: begin
            // pipeline: count c (mul_k0 to 3) registers the DSP products of chunk c (in chunk_r,
            // loaded the cycle before), loads chunk c + 1, and from the second cycle accumulates
            // the products of chunk c - 1; S_MUL_END adds the products of chunk 3 (R18)
            chunk_r <= cy_c;
            p0_r    <= mul_p0;
            p1_r    <= mul_p1;
            p2_r    <= mul_p2;
            mul_v   <= 1'b1;
            if (mul_v) begin
                acc     <= mul_acc;
                mul_stk <= mul_stk | (acc[15:0] != 16'd0);
            end
            count <= count + 7'd1;
            if (count == 7'd3) state <= S_MUL_END;
        end

        // R18 (P2i Lab): S_MUL_END: mul_acc = product bits 127:48 (acc + the products of chunk 3), me_stk = the sticky bits so far with
        // those that this last add shifts out
        // R22 (P2i Lab): S_M27: p27_r, the product of the two 27-bit significands, is the bits 127:74
        // of S_MUL's 128-bit frame (the bits below it zero): X as S_MUL_END makes it, with no
        // round or sticky bit (+p2i_mul27_break: the exponent kept for a clear top bit)
        S_MUL_END, S_M27: begin
            xe = 1'b1;
            state <= S_RND1;
        end

        // quotient in [1, 2): divide 2 x dividend when the dividend is the smaller (R below)
        S_DIVSET: state <= S_DIV;

        S_DIV: begin
            // one quotient bit: remainder >= divisor ? (R, Q below)
            ee = r_dm1 && (sp_brk != 6'd1);
            count <= count + 7'd1;
            if (op_prem) begin
                if (count == { 1'b0, r_steps }) state <= S_PREM_END;
            end else if (count == r11_last) state <= S_DIV_END;     // R11: 25, 54 or 65 bits
        end

        S_PREMSET: begin
            // D = r_exp - r_eb (se_sum: the normalized operands' exponents); X = |a|, Y = |b|; R <= X. r_exp takes the modulus's exponent
            // (exone, below), but for D of 64 and more
            r_steps <= pm_n;
            if (se_sum[17]) begin
                // |a| in [|b|/2, |b|): the nearest quotient may be 1; a in the frame of b (premx: R = X is twice that)
                // else quotient 0: the remainder is a (exact)
                ee = prem1 && pm_m1;
                state <= (prem1 && pm_m1) ? S_PREM1RND : S_NORM;
            end else begin
                // D < 64: D + 1 quotient bits; the remainder has the modulus's exponent
                // else a partial remainder (C2 = 1): N = 32 + (D mod 32) quotient bits (as a real
                // x87; the manual: between 32 and 63), the exponent drops by at least N
                ee = 1'b1;
                r_c2  <= pm_ge64;
                state <= S_DIV;
            end
        end

        S_PREM_END: begin
            // P2i Lab (premx, space only, 2026-12-23): the last step left twice the remainder of the chopped quotient in R; X takes the
            // remainder. FPREM1 compares twice the remainder with the modulus: R as it is (it was halved here and doubled there).
            xe = 1'b1;
            state <= (prem1 && !r_c2) ? S_PREM1RND : S_NORM;
        end

        S_PREM1RND: begin
            // FPREM1: the quotient rounds up when 2r > |b|, or 2r = |b| and Q is odd
            xe = 1'b1;
            state <= (add_r[68] && !(add_z && !Q[0])) ? S_PREM1SUB : S_NORM;
        end

        S_PREM1SUB: begin
            // r - |b|: magnitude |b| - r, the other sign; Q + 1 (below)
            xe = 1'b1;
            r_sign <= !r_sign;
            state  <= S_NORM;
        end

        S_DIV_END, S_SQRT_END: begin
            // 65 quotient / root bits: 64 significand bits and the half bit; R11: 25 or 54 bits
            // (24 or 53 and the rounding bit) at the top, zeros below, r11_st the sticky bit
            // (+p2i_r11_break=2: 24 or 53 bits, no rounding bit)
            xe = 1'b1;
            state <= S_RND1;
        end

        S_SQRTSET: begin
            // root = floor(sqrt(sig x 2^65)), or of 2 x sig: 65 bits; the radicand is read
            // 2 bits per step (sqpre: R takes the first two here)
            r_sqo <= sq_par;
            ee = 1'b1;
            state <= S_SQRT;
        end

        S_SQRT: begin
            count <= count + 7'd1;                                  // (R, Q below)
            if (count == r11_last) state <= S_SQRT_END;             // R11: 25, 54 or 65 bits
        end

        S_DEN: begin
            // shift right with sticky: a tiny result before its second rounding, or the
            // integer part of FIST / FRNDINT
            xe = 1'b1; xa = 1'b1;
            state <= S_RND1;
        end

        S_RND1: begin
            // P2i Lab (rndx, space only, 2026-12-23): the value rounded at the precision goes into X, its carry into r_cy: S_RND2 and the states
            // behind it read X only (they read R, masked again there: a second set of gates for the range check of FIST, its negation, the
            // result and X itself). R keeps the unrounded value, times 2 (X's bit 67 is 0 in every way here), and S_RND2 gives it back
            // to X for a tiny result, which is rounded again from it, and for a store that stops. +p2i_x87sp_break=8 (a broken
            // version): a tiny result is rounded again from the rounded value.
            xe = 1'b1;
            r_rnz <= x_rnz;
            r_c1r <= x_c1;
            if (rm_go) begin
                // R25 (P2i Lab, rnd1m): S_RND2's last branch here: z_n and fl_n are the rounded value and its flags
                // in this cycle; done, with early in this
                // cycle (r_in2 stays clear: no second early).
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= fl_n;
                busy  <= 1'b0;
                done  <= 1'b1;
                state <= S_IDLE;
            end else begin
                // R20 (P2i Lab): S_RND2's decisions that do not depend on the carry (its early result)
                r_in2  <= 1'b1;
                r_ea0  <= !e20_other && (r_exp != 18'd0) && !em_hi && !(em_a1 && r_exp[0]);
                r_ea1  <= !e20_other && !em_hi && !em_a1;
                r_expp <= e_p1;
                state  <= S_RND2;
            end
        end

        S_RND2: begin
            r_dist <= dn_dist;
            // (exone: r_exp takes the sum in every way: the wraps' and FPREM's exponents and FRNDINT's 403Eh are read behind this state, no
            // other one is, but a stopped store's, which stays: of the memory formats none changes it)
            ee = !op_tof;
            if (op_toi) begin
                // integer magnitude (no carry: at most 2^63 after a shift, exact otherwise)
                if (t1_go) begin
                    // R24 (P2i Lab): S_TOINT's work here, on X (ti_ovf; the adder's 0 - X; z below)
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= ti_ovf ? 7'b1000000 : { 4'd0, r_rnz, 1'b0, r_c1r };
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= S_IDLE;
                end else state <= S_TOINT;
            end else if (op_rnd)
                // FRNDINT: normalize the rounded integer (exact)
                state <= S_NORM;
            else if (r_den) begin
                // second rounding of a tiny result (UE masked): exponent 0, or 1 if it rounded up to a normal (z below)
                r_ek <= 1'b1;
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 3'd0, r_rnz, r_rnz, r_de, r_c1r };
                state <= S_OUT;
            end else if (rd_tiny) begin
                if (r_um) begin
                    // tiny: denormalize the unrounded value, round again (r_dist: above)
                    xe = (sp_brk != 6'd8); x_back = 1'b1;
                    r_den  <= 1'b1;
                    state  <= S_DEN;
                end else begin
                    state <= S_OUT;
                    if (op_tof) begin
                        // unmasked underflow of FST m32/m64: nothing is stored, UE alone (as the real x87)
                        xe = 1'b1; x_back = 1'b1;
                        { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 3'd0, 1'b1, 1'b0, r_de, 1'b0 };
                    end else begin
                        // unmasked underflow to a register: unbounded rounding, exponent + 24576;
                        // when the wrap cannot bring it into range (FSCALE): zero,
                        // whatever the rounding (a real x87)
                        xe = se_le0;
                        r_ek <= se_le0;
                        { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 3'd0, 1'b1, r_rnz || se_le0, r_de, r_c1r && !se_le0 };
                    end
                end
            end else if (rd_ovf) begin
                state <= S_OUT;
                r_e1  <= 1'b1;
                if (r_om) begin
                    // infinity, or the largest finite value (its exponent one less than all ones)
                    r_ek <= 1'b1;
                    r_ex <= !(rn || rdir) && (sp_brk != 6'd15);
                    xe = 1'b1; xk1 = rn || rdir; x_max = !(rn || rdir);
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 2'd0, 1'b1, 1'b0, 1'b1, r_de, rn || rdir };
                end else if (op_tof) begin
                    // unmasked overflow of FST m32/m64: nothing is stored, OE alone (as the real x87)
                    xe = 1'b1; x_back = 1'b1;
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 2'd0, 1'b1, 1'b0, 1'b0, r_de, 1'b0 };
                end else begin
                    // unmasked overflow to a register: exponent - 24576;
                    // when the wrap cannot bring it into range (FSCALE): infinity,
                    // whatever the rounding, PE and C1 (a real x87)
                    xe = se_gtm; xk1 = 1'b1;
                    r_ek <= se_gtm;
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 2'd0, 1'b1, 1'b0, r_rnz || se_gtm, r_de, r_c1r || se_gtm };
                end
            end else begin
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 4'd0, r_rnz, r_de, r_c1r };
                if (op_prem) state <= S_OUT;               // (the exponent behind the carry: se_sum)
                else begin
                    // R5 (P2i Lab): a result in range is done here, with S_OUT's work: z takes z_n
                    // synthesis translate_off
                    if (!early) $display("R20-MISS %t: a result in range without early", $time);
                    // synthesis translate_on
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= S_IDLE;
                end
            end
        end

        S_NEG: begin
            // FILD of a negative integer: its magnitude (-a mod 2^64)
            xe = 1'b1;
            state <= S_NORM;
        end

        S_TOINT: begin
            // range check, two's complement (z below)
            { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= ti_ovf ? 7'b1000000 : { 4'd0, r_rnz, 1'b0, r_c1r };
            busy  <= 1'b0;
            done  <= 1'b1;
            state <= S_IDLE;
        end

        // P2i Lab (deadst, space only, 2026-12-23): FIST of a NaN, an infinity, a number of 2^64 and more, or an operand of unsupported format:
        // the integer indefinite, IE; a compare with an operand of unsupported format: unordered, IE. Since R16 nothing else comes to
        // these two states. Gone with it: the registers of the compare that S_CMP read, r_ovf, S_NORM's carry out (X's bit 67, which no
        // way into S_NORM leaves), FRNDINT's second pass through the rounding (r_pass2, r_pe1, r_c1: S_NORM ends it), r_tiny (r_den).
        // +p2i_x87sp_break=9 (a broken version): S_CMP gives "equal" too.
        S_TOINT2, S_CMP: begin
            { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= 7'b1000000;
            busy  <= 1'b0;
            done  <= 1'b1;
            state <= S_IDLE;
        end

        S_NAN: begin
            r_sign <= nan_pick_b ? r_sb : r_sign;
            xe = nan_pick_b; xa = 1'b1; xkq = 1'b1;
            state  <= S_OUT;
        end

        S_OUT: begin
            busy  <= 1'b0;                                          // (z below)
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

    // P2i Lab (xsum): X. +p2i_x87sp_break=13 (a broken version): S_ADD's carry loses the bit it shifts out.
    // synthesis translate_off
    if (rst_n && ((st_lsh && (ye !== yl)) || (se_set && ye && !op_tred && (cl_opd || !(op_add || (op_mul && mul_go))))))
        $fatal(1, "P2I XSNORM MISMATCH: Y written %b, where the left shifter works %b (state %0d, operation %0d, the first operand is the result %b)", ye, yl, state, r_op, cl_opd);
    // synthesis translate_on
    xs = { (st_lsh && !yl) || (state == S_DEN) || (se_set && op_toi), (state != S_IDLE) && !(st_lsh && !yl) };       // (xsnorm)
    xt = { (state == S_DIV_END) || (state == S_SQRT_END) || (state == S_PREM_END) || (state == S_PREM1RND) || x_back,
           (state == S_RND1) || (state == S_PREM_END) || (state == S_PREM1RND) || x_back };
    xv = { (state == S_MUL_END) || (state == S_M27),
           (state == S_ADD) || (state == S_ADDNEG) || (state == S_NEG) || (state == S_PREM1SUB) || (state == S_M27) || x_max };
    case (xs)
    2'd0:    xm = { ma, 3'b000 };
    2'd1:    xm = Y;
    2'd2:    xm = lsh_out;
    default: xm = rsh_out;
    endcase
    case (xt)
    2'd1:    xn = { rnd_sig, 3'b000 };
    2'd2:    xn = { Q, r11_st, 1'b0 };
    2'd3:    xn = R[67:1];
    default: xn = { cv, 3'b000 };        // P2i Lab (cvtx): 0 but in the start's clock of OP_FROMI
    endcase
    case (xv)
    2'd1:    xw = { add_r[67] && (state == S_ADD) && !r_sub, add_r[66:0] };
    2'd2:    xw = { mul_acc[79:14], (mul_acc[13:0] != 14'd0) || me_stk, 1'b0 };
    2'd3:    xw = { p27_r, 14'd0 };
    default: xw = 68'd0;
    endcase
    if (xe) begin
        X[64:0] <= (xm[64:0] & {65{xa}}) | xn[64:0] |
                   (xw[67] ? { xw[65:2], xw[1] || (xw[0] && (sp_brk != 6'd13)) } : xw[64:0]);
        X[66]   <= (xm[66] && xa) || xn[66] || xw[67] || xw[66] || xk1;
    end
    if (xe || xkq)
        X[65]   <= (xe && ((xm[65] && xa) || xn[65] || (xw[67] ? xw[66] : xw[65]))) || xkq;
    // Y: the second operand, X, the right shifter, or FPTAN's modulus
    ys = { (state == S_ALIGN) || (se_set && (op_tred || (op_add && sh_set))), (se_set && !(op_add && sh_set)) || (state == S_NORMA) || (state == S_NORMB) };
    if (ye)
        case (ys)
        2'd0:    Y <= { mb, 3'b000 };
        2'd1:    Y <= X;
        2'd2:    Y <= rsh_out;
        default: Y <= 67'h6487ED5110B4611A6;
        endcase
    // R: a division's dividend, or twice it; the next remainder of a division, of a root (4 x it, with the next radicand bits); the root's
    // first radicand bits; S_RND1: twice the unrounded value
    re    = se_set || (state == S_DIVSET) || (state == S_PREMSET) || (state == S_SQRTSET) || (state == S_DIV) || (state == S_SQRT) ||
            (state == S_RND1);
    r_new = (se_set && op_sqrt) || (state == S_SQRTSET);
    rs    = { (state == S_DIV) || (state == S_SQRT), (state == S_SQRT) || (state == S_RND1) || ((se_set || (state == S_DIVSET)) && !add_r[68]) };
    if (re)
        if (r_new) R <= sq_ins;
        else
            case (rs)
            2'd0:    R <= { 1'b0, X };
            2'd1:    R <= { X, 1'b0 };
            2'd2:    R <= { dv_rs[66:0], 1'b0 };
            default: R <= { dv_rs[65:0], 2'b00 } | sq_ins;
            endcase
    // Q: the quotient, the root; FPREM1's rounding up: + 1 (its three low bits: the condition codes)
    if (se_set) Q <= 65'd0;
    else if ((state == S_DIV) || (state == S_SQRT)) Q <= { Q[63:0], 1'b0 } | dv_ins;
    else if (state == S_PREM1SUB) Q[2:0] <= Q[2:0] + 3'd1;
    // the exponent. S_ADD: + 1 for a carry; a product below 2: - 1 (+p2i_r16_break=1, +p2i_mul27_break: not)
    if (state == S_ADD) ee = xw[67] && (r16_break_sim != 2'd1);
    if ((state == S_MUL_END) || (state == S_M27)) ee = !xw[67] && !(m27_break_sim && (state == S_M27));
    es = { (se_set && ((op_add && !e_ge) || op_sc)) || !(se_set || (state == S_SQRTSET) || (state == S_RND2)),
           k_root || ((state == S_PREMSET) ? pm_ge64 && (!se_sum[17] || (sp_brk == 6'd2)) :
                                             !(se_set || (state == S_SQRTSET) || (state == S_RND2))) };
    if (ee)
        case (es)
        2'd0:    r_exp <= se_sum;
        2'd1:    r_exp <= { se_sum[17], se_sum[17:1] };
        2'd2:    r_exp <= sc_leg;
        default: r_exp <= stp;
        endcase
end

// P2i Lab (npk, timing only, 2026-12-20): THE RESULT. It counts from done on, while the unit waits: in every state of an operation the
// register takes what that state gives, whether the operation ends there or not.
// Three words come late and join in the last gate: S_NORM's value (the zeros before the leading one counted, then shifted out: behind
// them stood the choice between shifted or not, the three memory formats and the states, three gates), the rounded one, and the adder's.
// +p2i_npk_break=N (simulation only, broken versions): 1, S_NORM's value not shifted; 2, the result goes on changing when done.
// (xsum, 2026-12-23: z_n, which is X with its sign and exponent behind S_RND2 too, serves S_OUT and a positive integer; the adder gives the
// negative one; an integer out of range and a compare are single bits. zflag: an exponent of all ones or 0 goes in here.
// Check: "P2I X87REF" in fpu_core, the former unit's result. +p2i_x87sp_break=15, above: the largest finite value gets an exponent of all ones.)
(* keep = 1 *) wire zs_nrm = (state == S_NORM);
(* keep = 1 *) wire zs_rnd = (state == S_RND1) || ((state == S_RND2) && !op_toi) || (state == S_OUT) || (ti_fin && !ti_ovf && !ti_neg);
wire        zs_sgn = !((state == S_NORM) || (state == S_TOINT) || ((state == S_RND2) && op_toi) || se_set || (state == S_CMP) || (state == S_TOINT2));
wire        zs_exp = zs_sgn && !r_ek;
wire        zs_neg = ti_fin && !ti_ovf && ti_neg;
wire        zs_ind = (ti_fin && ti_ovf) || (state == S_TOINT2);
wire        zs_one = (state == S_OUT) && r_ek && r_e1;
wire [63:0] z_bits = { zs_ind && (r_op[3:0] == 4'd8), 31'd0, zs_ind && (r_op == OP_TOI32), 15'd0, zs_ind && (r_op == OP_TOI16), 12'd0,
                       (se_set && s_cun) || (state == S_CMP), (se_set && s_eq) || ((state == S_CMP) && (sp_brk == 6'd9)),
                       se_set && ((r16_break_sim == 2'd2) ? !s_lt : s_lt) };
always @(posedge clk)
    if (!rst_n) z <= 80'd0;
    else if ((state != S_IDLE) || (npk_break_sim == 2'd2)) begin
        z[79]    <= (pk_s && zs_nrm) || (r_sign && zs_sgn);
        z[78:65] <= (pk_e[14:1] & {14{zs_nrm}}) | (z_n[78:65] & {14{zs_exp}}) | {14{zs_one}};
        z[64]    <= (pk_e[0] && zs_nrm) || (z_n[64] && zs_exp) || (zs_one && !r_ex) || ((state == S_OUT) && r_den && X[66]);
        z[63:0]  <= (nk_x[66:3] & {64{zs_nrm}}) | (z_n[63:0] & {64{zs_rnd}}) | (add_r[66:3] & {64{zs_neg}}) | z_bits;
    end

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
    if (rst_n && rm_go && !(($signed(r_exp) > 18'sd0) && ($signed(r_exp) < 18'sh07FFE) && !op_tof && !e20_other))
        $display("R25-BAND %t: r_exp %h op %0d", $time, r_exp, r_op);
// synthesis translate_on
`endif

// synthesis translate_off
// P2i Lab (xcls): the classes as they were registered at the start, against the new ones, in every state of the operation
wire two_ops_in = (op == OP_ADD) || (op == OP_SUB) || (op == OP_MUL) || (op == OP_DIV) ||
                  (op == OP_CMP) || (op == OP_UCMP) || (op == OP_SCALE) || (op == OP_PREM) || (op == OP_PREM1);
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
        p2i_xc_ref <= { p2i_xc_a, p2i_xc_b,
                        ((ea == 15'd0) && (ma != 64'd0)) || (two_ops_in && (eb == 15'd0) && (mb != 64'd0)) || de_in };
    // (x87pre: the classes that an operation reads: none for a conversion from memory, the first operand's alone for one operand;
    // 2026-12-23: FPTAN's modulus has none, clres)
    if (rst_n && (state != S_IDLE) && !op_fi && !op_ff &&
        (({ ca_nan, ca_inf, ca_snan, ca_zero, ca_den, ca_unsup } !== p2i_xc_ref[12:7]) ||
         (two_ops && ({ cb_nan, cb_inf, cb_snan, cb_zero, cb_den, cb_unsup } !== p2i_xc_ref[6:1]))))
        $fatal(1, "P2I XCLS MISMATCH: classes %b %b, were %b (op %0d)", { ca_nan, ca_inf, ca_snan, ca_zero, ca_den, ca_unsup },
               { cb_nan, cb_inf, cb_snan, cb_zero, cb_den, cb_unsup }, p2i_xc_ref[12:1], r_op);
    if (rst_n && (state == S_SETUP)) begin
        if (!op_fi && !op_ff && (s_de !== p2i_xc_ref[0]))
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
// P2i Lab (spexp, timing only, 2026-12-24): how far the smaller one is shifted, from the exponents alone: the two differences, a - b and b - a, and
// the borrow of the first one, el: b's exponent is the larger one, and b is no zero (bz stands behind the top place, where it keeps the carry).
// Before, the compare of exponent and fraction (lt) stood in front of the one subtractor that the two differences shared, and of the
// whole shift. With equal exponents the distance is 0 either way and only the number to shift depends on the fractions: a's comes in the
// last gate (eq_a). Check "P2I SPEXP": the former distance and registers, in every clock of the operand state. +p2i_spexp_break=N (simulation
// only, broken versions for it): 1, equal exponents always shift b's number; 2, bz is not looked at; 3, a far number's lost bits are not told.
reg  [1:0]  spexp_break_sim = 2'd0;
(* keep *) wire [16:0] d_ab = { 1'b1, bz && (spexp_break_sim != 2'd2), a[38:24] } - { 2'b00, b[38:24] };
(* keep *) wire [14:0] d_ba = b[38:24] - a[38:24];
wire        el    = !d_ab[16];
wire [4:0]  d     = el ? d_ba[4:0] : d_ab[4:0];
wire [23:0] sml   = el ? a[23:0] : b[23:0];
wire        eq_a  = lt && !el && (spexp_break_sim != 2'd1);
// P2i Lab (sp24al, timing only, 2026-12-17): the alignment in two parts: by 4, 8 ... 28 places here, by 0 to 3 in the result
// state (ss below). This state is full (the registers' bypasses, the compare of the two numbers, the shift), the result
// state had two nanoseconds left. The bits that the first part loses: those of sh0's digits below the shift (none of its
// two low bits), each digit's OR taken from both operands before their compare is known.
wire [25:0] sh0   = { sml, 2'b00 };
wire [25:0] sh4a  = (d[3:2] == 2'd3) ? { 12'd0, sh0[25:12] } : (d[3:2] == 2'd2) ? { 8'd0, sh0[25:8] } :
                    (d[3:2] == 2'd1) ? { 4'd0, sh0[25:4] } : sh0;
wire [6:0]  nza   = { |a[23:22], |a[21:18], |a[17:14], |a[13:10], |a[9:6], |a[5:2], |a[1:0] };
wire [6:0]  nzb   = { |b[23:22], |b[21:18], |b[17:14], |b[13:10], |b[9:6], |b[5:2], |b[1:0] };
// (spexp: the lost bits and "32 places or more" for each of the two differences; el chooses last)
wire        lo_ab = |(nzb & ~(7'h7F << d_ab[4:2])) && (brk != 3'd1);
wire        lo_ba = |(nza & ~(7'h7F << d_ba[4:2])) && (brk != 3'd1);
wire        fr_ab = (d_ab[14:5] != 10'd0);
wire        fr_ba = (d_ba[14:5] != 10'd0);
wire        far   = el ? fr_ba : fr_ab;
(* keep *) wire sk_ab = fr_ab ? b[23] && (spexp_break_sim != 2'd3) : lo_ab;
(* keep *) wire sk_ba = fr_ba ? a[23] && (spexp_break_sim != 2'd3) : lo_ba;
wire [25:0] sh4_n = far ? 26'd0 : d[4] ? { 16'd0, sh4a[25:16] } : eq_a ? { a[23:0], 2'b00 } : sh4a;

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
// (spexp: from the former distance and the former smaller number)
wire [14:0] rf_d  = lt ? b[38:24] - a[38:24] : a[38:24] - b[38:24];
wire [23:0] rf_s  = lt ? a[23:0] : b[23:0];
wire [25:0] rf_0  = { rf_s, 2'b00 };
wire        rf_f  = (rf_d[14:5] != 10'd0);
wire [25:0] rf_4a = rf_0 >> { rf_d[3:2], 2'b00 };
wire [25:0] rf_4  = rf_f ? 26'd0 : rf_d[4] ? { 16'd0, rf_4a[25:16] } : rf_4a;
wire [6:0]  rf_n  = lt ? nza : nzb;
wire        rf_k  = rf_f ? rf_s[23] : (|(rf_n & ~(7'h7F << rf_d[4:2])) && (brk != 3'd1));
initial if (!$value$plusargs("p2i_spexp_break=%d", spexp_break_sim)) spexp_break_sim = 2'd0;
integer     spexp_n = 0, spexp_e = 0, spexp_z = 0, spexp_f = 0;
always @(posedge clk) if (rst_n && en) begin
    if ({ d, sh4_n, el ? sk_ba : sk_ab } !== { rf_d[4:0], rf_4, rf_k })
        $fatal(1, "P2I SPEXP MISMATCH: %h and %h (b zero %b): distance %0d shifted %h lost %b, before %0d %h %b", a, b, bz, d, sh4_n, el ? sk_ba : sk_ab,
               rf_d, rf_4, rf_k);
    if (go) begin
        spexp_n = spexp_n + 1;
        if (eq_a) spexp_e = spexp_e + 1;
        if (bz)   spexp_z = spexp_z + 1;
        if (far)  spexp_f = spexp_f + 1;
    end
end
final $display("[fpu_sp24] spexp coverage: %0d operations started, equal exponents with a's fraction smaller %0d, b a zero %0d, 32 places or more %0d",
               spexp_n, spexp_e, spexp_z, spexp_f);
wire [25:0] sh1   = (rf_d[4:3] == 2'd3) ? { 24'd0, rf_0[25:24] } : (rf_d[4:3] == 2'd2) ? { 16'd0, rf_0[25:16] } :
                    (rf_d[4:3] == 2'd1) ? { 8'd0, rf_0[25:8] } : rf_0;
wire        sk1   = (rf_d[4:3] == 2'd3) ? (rf_0[23:2] != 22'd0) : (rf_d[4:3] == 2'd2) ? (rf_0[15:2] != 14'd0) :
                    (rf_d[4:3] == 2'd1) ? (rf_0[7:2] != 6'd0) : 1'b0;
wire [25:0] sh2   = sh1 >> rf_d[2:0];
wire        sk2   = |(sh1[6:0] & ~(7'h7F << rf_d[2:0]));
reg  [26:0] ss_ref;
reg         ss_on = 1'b0;
always @(posedge clk) begin
    if (en) begin
        ss_ref <= rf_f ? { 26'd0, rf_s[23] } : { sh2, (sk1 || sk2) && (brk != 3'd1) };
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
    sh4 <= sh4_n;                                        // (spexp)
    sk4 <= el ? sk_ba : sk_ab;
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

// synthesis translate_off
// P2i Lab (x87sp, 2026-12-23): fpu_arith as it was before its space changes (its checks and comments left out): the reference of the check
// "P2I X87REF" in fpu_core. Simulation only.
module fpu_arith_ref (
    input             clk,
    input             rst_n,
    input             start,
    input             abort,
    input      [4:0]  op,
    input      [79:0] a,
    input      [79:0] b,
    input      [1:0]  rc,
    input      [1:0]  pc,
    input             om,
    input             um,
    input             keep_snan,
    input             de_in,
    input             fast,
    input      [1:0]  kz_a,
    input      [1:0]  kz_b,
    input      [63:0] fm,
    input             fm_f32,
    output reg        busy,
    output reg        done,
    output reg [79:0] z,
    output reg        f_ie,
    output reg        f_ze,
    output reg        f_oe,
    output reg        f_ue,
    output reg        f_pe,
    output reg        f_de,
    output reg        f_c1,
    output reg [4:0]  f_q,
    output reg [15:0] zexp,
    output            early,
    output     [79:0] z_n,
    output     [6:0]  fl_n,
    output            p3ok,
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
localparam [4:0] OP_SCALE  = 5'd16;
localparam [4:0] OP_PREM   = 5'd17;
localparam [4:0] OP_PREM1  = 5'd18;
localparam [4:0] OP_XTRACT = 5'd19;
localparam [4:0] OP_TRED   = 5'd20;
localparam [63:0] SIG_ONE  = 64'h8000000000000000;
localparam [63:0] SIG_QNAN = 64'hC000000000000000;
localparam [1:0] FMT_EXT = 2'd0;
localparam [1:0] FMT_F32 = 2'd1;
localparam [1:0] FMT_F64 = 2'd2;
localparam [4:0] S_IDLE     = 5'd0;
localparam [4:0] S_ALIGN    = 5'd1;
localparam [4:0] S_ADD      = 5'd2;
localparam [4:0] S_NORM     = 5'd3;
localparam [4:0] S_NORMA    = 5'd4;
localparam [4:0] S_NORMB    = 5'd5;
localparam [4:0] S_MUL      = 5'd6;
localparam [4:0] S_MUL_END  = 5'd7;
localparam [4:0] S_DIVSET   = 5'd8;
localparam [4:0] S_DIV      = 5'd9;
localparam [4:0] S_DIV_END  = 5'd10;
localparam [4:0] S_SQRTSET  = 5'd11;
localparam [4:0] S_SQRT     = 5'd12;
localparam [4:0] S_SQRT_END = 5'd13;
localparam [4:0] S_DEN      = 5'd14;
localparam [4:0] S_RND1     = 5'd15;
localparam [4:0] S_RND2     = 5'd16;
localparam [4:0] S_NEG      = 5'd17;
localparam [4:0] S_TOINT    = 5'd18;
localparam [4:0] S_TOINT2   = 5'd19;
localparam [4:0] S_ADDNEG   = 5'd20;
localparam [4:0] S_CMP      = 5'd21;
localparam [4:0] S_NAN      = 5'd22;
localparam [4:0] S_OUT      = 5'd23;
localparam [4:0] S_SETUP    = 5'd24;
localparam [4:0] S_PREMSET  = 5'd25;
localparam [4:0] S_PREM_END = 5'd26;
localparam [4:0] S_PREM1RND = 5'd27;
localparam [4:0] S_PREM1SUB = 5'd28;
localparam [4:0] S_M27      = 5'd29;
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
function [17:0] clamp68;
    input signed [17:0] d;
    begin
        clamp68 = (d >= 18'sd68) ? 18'd68 : d[17:0];
    end
endfunction
function [3:0] min15;
    input [17:0] d;
    begin
        min15 = (d >= 18'd15) ? 4'd15 : d[3:0];
    end
endfunction
function [63:0] int_indef;
    input [4:0] o;
    begin
        int_indef = (o == OP_TOI16) ? 64'h0000000000008000 :
                    (o == OP_TOI32) ? 64'h0000000080000000 : 64'h8000000000000000;
    end
endfunction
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
reg [79:0] z_old;
reg [4:0]  state;
reg [6:0]  count;
reg [4:0]  r_op;
reg [5:0]  r_steps;
reg signed [17:0] r_eb2;
reg        r_c2;
reg        r_qv;
reg [1:0]  r_rc;
reg [1:0]  r_pc;
reg [1:0]  r_fmt;
reg        r_om, r_um;
reg        r_keep;
reg        r_dein;
reg        r_fast;
reg        r_sign;
reg        r_sb;
reg        r_sub;
reg [14:0] r_ea, r_eb;
reg signed [17:0] r_exp;
reg [17:0] r_dist;
reg [3:0]  amt_r;
reg [67:0] X;
reg [67:0] Y;
reg [67:0] R;
reg [64:0] Q;
reg [79:0] acc;
reg [63:0] mul_a;
reg [15:0] chunk_r;
reg [42:0] p0_r, p1_r;
reg [25:0] p2_r;
reg        mul_v;
reg        mul_stk;
reg [53:0] p27_r;
reg        norm_y;
reg [3:0]  lz_r;
reg        lz_ok;
reg        r_ie, r_ze, r_de;
reg        r_pe1, r_c1;
reg        r_pass2;
reg        r_tiny;
reg        r_den;
reg        r_rnz, r_tie, r_c1r;
reg        r_in2;
reg        r_ea0, r_ea1;
reg [14:0] r_expp;
reg        r_ovf;
reg        r_cun, r_bz, r_egt, r_eeq, r_cie, r_cde;
reg        r_cge, r_caz;
reg        ca_emax, ca_ezero, ca_z0, ca_z1, ca_m62, ca_m63;
reg        cb_emax, cb_ezero, cb_z0, cb_z1, cb_m62, cb_m63;
localparam [1:0] xcls_break_sim = 2'd0;
wire       ca_nan   = ca_emax && !(ca_z0 && ca_z1 && !ca_m62);
wire       ca_inf   = ca_emax && ca_z0 && ca_z1 && !ca_m62;
wire       ca_snan  = ca_emax && !(ca_z0 && ca_z1) && !ca_m62;
wire       ca_zero  = !ca_emax && ca_z0 && ca_z1 && !ca_m62 && !ca_m63;
wire       ca_den   = ca_ezero && !(ca_z0 && ca_z1 && !ca_m62 && !ca_m63);
wire       ca_unsup = !ca_ezero && !ca_m63;
wire       cb_nan   = cb_emax && !(cb_z0 && cb_z1 && !cb_m62);
wire       cb_inf   = cb_emax && cb_z0 && cb_z1 && !cb_m62;
wire       cb_snan  = cb_emax && !(cb_z0 && cb_z1) && !cb_m62;
wire       cb_zero  = !cb_emax && cb_z0 && cb_z1 && !cb_m62 && !cb_m63;
wire       cb_den   = cb_ezero && !(cb_z0 && cb_z1 && !cb_m62 && !cb_m63);
wire       cb_unsup = !cb_ezero && !cb_m63;
reg        cf_emax, cf_ezero, cf_fzero, cf_fsnan;
wire        sa = a[79];
wire [14:0] ea = a[78:64];
wire [63:0] ma = a[63:0];
wire        sb = b[79];
wire [14:0] eb = b[78:64];
wire [63:0] mb = b[63:0];
localparam x87cf_break_sim = 1'b0;
wire f32_c = fm_f32 && !x87cf_break_sim;
wire two_ops_in = (op == OP_ADD) || (op == OP_SUB) || (op == OP_MUL) || (op == OP_DIV) ||
                  (op == OP_CMP) || (op == OP_UCMP) || (op == OP_SCALE) || (op == OP_PREM) || (op == OP_PREM1);
wire two_ops = (r_op == OP_ADD) || (r_op == OP_SUB) || (r_op == OP_MUL) || (r_op == OP_DIV) ||
               (r_op == OP_CMP) || (r_op == OP_UCMP) || (r_op == OP_SCALE) || (r_op == OP_PREM) ||
               (r_op == OP_PREM1);
wire op_prem = (r_op == OP_PREM) || (r_op == OP_PREM1) || (r_op == OP_TRED);
wire prem1   = (r_op == OP_PREM1) || (r_op == OP_TRED);
localparam r5_off_sim = 1'b0;
localparam r5_break_sim = 1'b0;
localparam r16_off_sim = 1'b0;
localparam prempd_off_sim = 1'b0;
localparam [1:0] r16_break_sim = 2'd0;
localparam r17_off_sim = 1'b0;
localparam [2:0] r17_break_sim = 3'd0;
localparam r18_off_sim = 1'b0;
localparam r18_break_sim = 1'b0;
localparam r20_off_sim = 1'b0;
localparam [1:0] r20_break_sim = 2'd0;
localparam m4_break_sim = 1'b0;
localparam r11_off_sim = 1'b0;
localparam [1:0] r11_break_sim = 2'd0;
localparam m27_off_sim = 1'b0;
localparam m27_break_sim = 1'b0;
localparam sh_off_sim = 1'b0;
localparam [1:0] sh_break_sim = 2'd0;
localparam t1_off_sim = 1'b0;
localparam t1_break_sim = 1'b0;
`ifdef P2I_CORE_FAST
localparam rm_off_sim = 1'b0;
localparam [2:0] rm_break_sim = 3'd0;
`endif
reg  op_toi_r;
wire op_toi  = op_toi_r;
localparam optoi_break_sim = 1'b0;
wire op_cmp  = (r_op == OP_CMP) || (r_op == OP_UCMP);
wire unsup   = ca_unsup || (two_ops && cb_unsup);
wire s_de    = ca_den || (two_ops && cb_den && (xcls_break_sim != 2'd3)) || r_dein;
wire nb_nan   = two_ops && cb_nan;
wire nb_snan  = two_ops && cb_snan;
wire nan_case = ca_nan || nb_nan;
wire nan_inv  = ca_snan || nb_snan;
wire nan_cmp  = ca_nan && nb_nan && (ca_snan == nb_snan);
wire nan_b    = (ca_snan && !nb_snan) ? nb_nan : (nb_snan && !ca_snan) ? !ca_nan : !ca_nan;
wire sb_eff   = r_sb ^ (r_op == OP_SUB);
wire sign_xor = r_sign ^ r_sb;
wire [63:0] sig_a = X[66:3];
wire [63:0] sig_b = Y[66:3];
wire        f32_s = X[34];
wire [7:0]  f32_e = X[33:26];
wire [22:0] f32_f = X[25:3];
wire        f64_s = X[66];
wire [10:0] f64_e = X[65:55];
wire [51:0] f64_f = X[54:3];
reg                r_ea_b0, r_eb_b0;
localparam [1:0] xexp_break_sim = 2'd0;
wire signed [17:0] ea_eff = $signed({ 3'd0, r_ea[14:1], (xexp_break_sim == 2'd1) ? r_ea[0] : r_ea_b0 });
wire signed [17:0] eb_eff = $signed({ 3'd0, r_eb[14:1], (xexp_break_sim == 2'd1) ? r_eb[0] : r_eb_b0 });
wire [15:0]        xd_ab  = { 1'b0, ea_eff[14:0] } - { 1'b0, eb_eff[14:0] };
wire [15:0]        xd_ba  = { 1'b0, eb_eff[14:0] } - { 1'b0, ea_eff[14:0] };
wire               e_ge   = !xd_ab[15];
wire signed [17:0] e_ad   = $signed({ 3'd0, e_ge ? xd_ab[14:0] : xd_ba[14:0] });
function xd6;
    input [14:0] d;
    xd6 = (d[14:6] != 9'd0);
endfunction
function [3:0] xd3;
    input [14:0] d;
    input        lim;
    xd3 = (((d[14:7] != 8'd0) || (d[6] && (d[5:2] != 4'd0))) && lim) ? 4'd4 : d[3:0];
endfunction
wire signed [17:0] e_int  = 18'sh403E - ea_eff;
wire [14:0] sc_d   = 15'h400E - r_eb;
wire [16:0] sc_mag = (r_eb >= 15'h400F) ? 17'h10000 : (r_eb < 15'h3FFF) ? 17'd0 :
                     { 1'b0, sig_b[63:48] >> sc_d[3:0] };
wire signed [17:0] sc_n = r_sb ? -$signed({ 1'b0, sc_mag }) : $signed({ 1'b0, sc_mag });
wire is_toi = op_toi;
wire        rn   = (r_rc == 2'd0);
wire        rdir = r_sign ? (r_rc == 2'd1) : (r_rc == 2'd2);
wire        p80  = (r_pc == 2'd3) || (r_pc == 2'd1);
wire        p32  = (r_pc == 2'd0);
wire [67:0] rnd_mask = p80 ? 68'h7 : p32 ? 68'h7FFFFFFFFFF : 68'h3FFF;
wire [67:0] rnd_half = p80 ? 68'h4 : p32 ? 68'h40000000000 : 68'h2000;
wire [67:0] rnd_lsb  = p80 ? 68'h8 : p32 ? 68'h80000000000 : 68'h4000;
wire [67:0] rnd_inc  = rn ? rnd_half : (rdir ? rnd_mask : 68'd0);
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
wire        rnd_carry = R[67];
wire signed [17:0] e_after = r_exp + (rnd_carry ? 18'sd1 : 18'sd0);
wire [63:0] sig_mask = p80 ? 64'd0 : p32 ? 64'h000000FFFFFFFFFF : 64'h00000000000007FF;
wire [63:0] sig_lsb  = p80 ? 64'd1 : p32 ? 64'h0000010000000000 : 64'h0000000000000800;
wire [63:0] r_sigf   = rnd_carry ? SIG_ONE :
                       (R[66:3] & ~sig_mask & ~(r_tie ? sig_lsb : 64'd0));
wire        now_tiny = (r_exp < 18'sd0) || !rnd_carry;
wire signed [17:0] r_emax = (r_fmt == FMT_F32) ? 18'sh000FE :
                            (r_fmt == FMT_F64) ? 18'sh007FE : 18'sh07FFE;
wire        wrap_ok = (r_fmt == FMT_EXT) && ((r_op <= OP_SQRT) || (r_op == OP_SCALE) || op_prem);
wire [17:0] den_dist = clamp68(18'sd1 - r_exp);
wire        e20_other = is_toi || ((r_op == OP_RNDINT) && !r_pass2) || r_den || op_prem ||
                        r5_off_sim || r20_off_sim;
`ifndef P2I_CORE_FAST
assign early = r_in2 && (rnd_carry ? r_ea1 : r_ea0);
assign z_n   = pack(r_fmt, r_sign,
                    (rnd_carry && !r5_break_sim && (r20_break_sim != 2'd1)) ? r_expp : r_exp[14:0], r_sigf);
assign fl_n  = { r_ie, r_ze, 1'b0, 1'b0, (r_rnz || r_pe1) && (r20_break_sim != 2'd2), r_de, r_c1r || r_c1 };
`endif
wire        t1_go  = r_fast && !t1_off_sim && is_toi && (state == S_RND2);
wire [63:0] t1_m   = r_sigf;
wire        t1_ovf =
    (r_op == OP_TOI16) ? ((t1_m[63:15] != 49'd0) && !(r_sign && (t1_m == 64'h0000000000008000))) :
    (r_op == OP_TOI32) ? ((t1_m[63:31] != 33'd0) && !(r_sign && (t1_m == 64'h0000000080000000))) :
                         (t1_m[63] && !(r_sign && (t1_m == 64'h8000000000000000)));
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
    S_RND1:   begin add_p = X; add_q = rnd_inc; add_sub = 1'b0; end
`endif
    S_PREM1RND: begin add_p = { R[66:0], 1'b0 }; add_q = Y; add_sub = 1'b1; end
    S_PREM1SUB: begin add_p = Y; add_q = R; add_sub = 1'b1; end
    S_NEG, S_TOINT, S_ADDNEG: begin add_p = 68'd0; add_q = X; add_sub = 1'b1; end
    S_RND2:   if (t1_go) begin add_p = 68'd0; add_q = { R[67:4], R[3] && !r_tie, 3'b000 }; add_sub = 1'b1; end
    default: ;
    endcase
end
wire [68:0] add_r  = { 1'b0, add_p } + { 1'b0, add_sub ? ~add_q : add_q } + { 68'd0, add_sub };
wire        add_z  = (add_r[67:0] == 68'd0);
`ifdef P2I_CORE_FAST
reg         r_rmgo;
reg         r_rmb;
always @(posedge clk)
    r_rmb <= r_rmgo && !r_den && ((r_exp[17:13] == 5'd1) || (r_exp[17:13] == 5'd2) ||
                                  ((rm_break_sim == 3'd4) && (r_exp[17:13] == 5'd0)));
wire        rm_go   = r_rmb && (state == S_RND1);
localparam rndadd_break_sim = 1'b0;
wire [67:0] rm_sum  = X + { rnd_inc[67:43], rnd_inc[42] && !rndadd_break_sim, rnd_inc[41:0] };
wire        rm_cy   = rm_sum[67] && (rm_break_sim != 3'd2);
wire [63:0] rm_sigf = rm_cy ? SIG_ONE :
                      (rm_sum[66:3] & ~sig_mask & ~((x_tie && (rm_break_sim != 3'd1)) ? sig_lsb : 64'd0));
wire [14:0] rm_exp  = rm_cy ? (r_exp[14:0] + 15'd1) : r_exp[14:0];
wire [79:0] rm_z    = { r_sign, rm_exp, rm_sigf };
wire [6:0]  rm_fl   = { r_ie, r_ze, 1'b0, 1'b0, (x_rnz || r_pe1) && (rm_break_sim != 3'd3), r_de,
                        x_c1 || r_c1 };
assign early = (r_in2 && (rnd_carry ? r_ea1 : r_ea0)) || rm_go;
assign z_n   = rm_go ? rm_z :
               pack(r_fmt, r_sign,
                    (rnd_carry && !r5_break_sim && (r20_break_sim != 2'd1)) ? r_expp : r_exp[14:0], r_sigf);
assign fl_n  = rm_go ? rm_fl :
               { r_ie, r_ze, 1'b0, 1'b0, (r_rnz || r_pe1) && (r20_break_sim != 2'd2), r_de, r_c1r || r_c1 };
`endif
wire        sh_set   = r_fast && !sh_off_sim && !r17_off_sim && (state == S_SETUP);
wire [14:0] xd_i     = 15'h403E - ea_eff[14:0] + ((sh_break_sim == 2'd2) ? 15'd1 : 15'd0);
wire        xd_lim   = (xexp_break_sim != 2'd2);
wire        xd_set   = sh_set && !r17_off_sim;
wire [6:0]  xd_oth   = !xd_set ? (r17_off_sim ? { 3'd0, amt_r } : r_dist[6:0])
                               : { xd6(xd_i), xd_i[5:4], xd3(xd_i, xd_lim) };
wire xd_add = xd_set && !op_toi;
wire [6:0]  xd_sab   = xd_add ? { xd6(xd_ab[14:0]), xd_ab[5:4], xd3(xd_ab[14:0], xd_lim) } : xd_oth;
wire [6:0]  xd_sba   = xd_add ? { xd6(xd_ba[14:0]), xd_ba[5:4], xd3(xd_ba[14:0], xd_lim) } : xd_oth;
wire [6:0]  rsh_d    = e_ge ? xd_sab : xd_sba;
wire rsh_iny = (state == S_ALIGN) || (xd_add && ((xexp_break_sim == 2'd3) ? (e_ge && (xd_ab != 16'd0)) : e_ge));
wire [67:0] rsh_in   = rsh_iny ? Y : X;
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
wire        rsh_last = !r17_off_sim || (r_dist <= 18'd15);
wire [67:0] lsh_in   = norm_y ? Y : X;
wire        lsh_top0 = (lsh_in[66:52] == 15'd0);
wire        lsh_g1   = !r17_off_sim && (lsh_in[66:51] == 16'd0);
wire        lsh_g2   = lsh_g1 && (lsh_in[50:35] == 16'd0);
wire        lsh_g3   = lsh_g2 && (lsh_in[34:19] == 16'd0);
wire [3:0]  lsh_cnt  = lzc15(lsh_in[66:52]);
wire [3:0]  lsh_f    = r17_off_sim ? (lsh_top0 ? 4'd15 : lz_r) : lsh_cnt;
wire [5:0]  lsh_amt  = lsh_g3 ? 6'd48 : lsh_g2 ? 6'd32 : lsh_g1 ? 6'd16 : { 2'd0, lsh_f };
wire [5:0]  lsh_eamt = ((r17_break_sim == 3'd3) && lsh_g2 && !lsh_g3) ? 6'd16 : lsh_amt;
wire [67:0] lsh_out  = lsh_g3 ? { lsh_in[19:0], 48'd0 } : lsh_g2 ? { lsh_in[35:0], 32'd0 } :
                       lsh_g1 ? { lsh_in[51:0], 16'd0 } : (lsh_in << lsh_f);
wire        lsh_go   = !r17_off_sim || lsh_top0 || lz_ok;
wire        lsh_fine = !r17_off_sim && !lsh_g1;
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
wire [1:0]  mul_k0    = (Y[50:3] == 48'd0) ? 2'd3 : (Y[34:3] == 32'd0) ? 2'd2 :
                        (Y[18:3] == 16'd0) ? 2'd1 : 2'd0;
wire [1:0]  mul_ci    = (state == S_MUL) ? (count[1:0] + 2'd1) : mul_k0;
wire [15:0] mul_chunk = (mul_ci == 2'd0) ? Y[18:3] :
                        (mul_ci == 2'd1) ? Y[34:19] :
                        (mul_ci == 2'd2) ? Y[50:35] : Y[66:51];
wire [42:0] mul_p0 = mul_a[26:0]  * chunk_r;
wire [42:0] mul_p1 = mul_a[53:27] * chunk_r;
wire [25:0] mul_p2 = mul_a[63:54] * chunk_r;
wire [79:0] mul_acc = { 16'd0, acc[79:16] } + { p2_r, 11'd0, p0_r } + { 10'd0, p1_r, 27'd0 };
wire        me_stk  = mul_stk || (!r18_break_sim && (acc[15:0] != 16'd0));
wire        m27_ok  = r_fast && !m27_off_sim && (X[39:3] == 37'd0) && (Y[39:3] == 37'd0);
wire [53:0] mul_p27 = X[66:40] * Y[66:40];
localparam mswap_off_sim = 1'b0;
localparam mswap_break_sim = 1'b0;
wire [1:0]  mx_k0    = (X[50:3] == 48'd0) ? 2'd3 : (X[34:3] == 32'd0) ? 2'd2 :
                       (X[18:3] == 16'd0) ? 2'd1 : 2'd0;
wire [15:0] mx_chunk = (mx_k0 == 2'd0) ? X[18:3] :
                       (mx_k0 == 2'd1) ? X[34:19] :
                       (mx_k0 == 2'd2) ? X[50:35] : X[66:51];
wire        mul_swap = r_fast && !mswap_off_sim && !m27_ok && (mx_k0 > mul_k0);
localparam mul1_off_sim = 1'b0;
localparam mul1_break_sim = 1'b0;
localparam mul1_nosw_sim = 1'b0;
`ifdef P2I_CORE_FAST
wire [1:0]  ms_kx    = kz_a;
wire [1:0]  ms_ky    = kz_b;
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
wire [1:0]  my_k1     = mul_k0 + 2'd1;
wire [15:0] my_chunk1 = (my_k1 == 2'd0) ? Y[18:3] : (my_k1 == 2'd1) ? Y[34:19] :
                        (my_k1 == 2'd2) ? Y[50:35] : Y[66:51];
wire [1:0]  mx_k1     = mx_k0 + 2'd1;
wire [15:0] mx_chunk1 = (mx_k1 == 2'd0) ? X[18:3] : (mx_k1 == 2'd1) ? X[34:19] :
                        (mx_k1 == 2'd2) ? X[50:35] : X[66:51];
always @(posedge clk) if (r_fast) p27_r <= mul_p27;
wire [63:0] toi_m = X[66:3];
wire toi_ovf =
    (r_op == OP_TOI16) ? ((toi_m[63:15] != 49'd0) && !(r_sign && (toi_m == 64'h0000000000008000))) :
    (r_op == OP_TOI32) ? ((toi_m[63:31] != 33'd0) && !(r_sign && (toi_m == 64'h0000000080000000))) :
                         (toi_m[63] && !(r_sign && (toi_m == 64'h8000000000000000)));
wire c_age = r_egt || (r_eeq && r_cge);
wire c_meq = r_eeq && r_caz;
wire c_eq  = !r_cun && (r_bz || ((r_sign == r_sb) && c_meq));
wire c_lt  = !r_cun && !c_eq && ((r_sign != r_sb) ? r_sign : (r_sign ? c_age : !c_age));
wire s_cun = ca_nan || cb_nan;
wire s_age = (ea_eff > eb_eff) || ((ea_eff == eb_eff) && add_r[68]);
wire s_meq = (ea_eff == eb_eff) && add_z;
wire s_eq  = !s_cun && ((ca_zero && cb_zero) || ((r_sign == r_sb) && s_meq));
wire s_lt  = !s_cun && !s_eq && ((r_sign != r_sb) ? r_sign : (r_sign ? s_age : !s_age));
wire s_cie = (r_op == OP_CMP) ? s_cun : (ca_snan || cb_snan);
wire s_cde = (ca_den || cb_den || r_dein) && !s_cun;
wire nan_pick_b = !r_cge || (r_caz && (r_sign || !r_sb));
wire norm_round = (r_op == OP_ADD) || (r_op == OP_SUB) || (r_op == OP_SCALE) || op_prem;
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
            r_op     <= op;
            op_toi_r <= (op == OP_TOI16) || (op == OP_TOI32) || ((op == OP_TOI64) && !optoi_break_sim);
            r_rc     <= rc;
            r_pc     <= pc;
            r_om     <= om;
            r_um     <= um;
            r_keep   <= keep_snan;
            r_sign   <= sa;
            r_sb     <= sb;
            r_ea     <= ea;
            r_eb     <= eb;
            r_ea_b0  <= ea[0] || (ea == 15'd0);
            r_eb_b0  <= eb[0] || (eb == 15'd0);
            X        <= { 1'b0, ma, 3'b000 };
            Y        <= { 1'b0, mb, 3'b000 };
            ca_emax  <= (ea == 15'h7FFF);
            ca_ezero <= (ea == 15'd0);
`ifdef P2I_CORE_FAST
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
            cf_emax  <= f32_c ? (fm[62:55] == 8'hFF)  : (fm[62:52] == 11'h7FF);
            cf_ezero <= f32_c ? (fm[62:55] == 8'd0)   : (fm[62:52] == 11'd0);
            cf_fzero <= f32_c ? (fm[54:32] == 23'd0)  : (fm[51:0] == 52'd0);
            cf_fsnan <= f32_c ? ((fm[54:32] != 23'd0) && !fm[54]) : ((fm[51:0] != 52'd0) && !fm[51]);
            r_dein   <= de_in;
            r_fast   <= fast;
            if (fast) begin
                mul_a   <= ms_swap ? mb : ma;
                chunk_r <= ms_swap ? ms_cx : ms_cy;
            end
`ifdef P2I_CORE_FAST
            r_rmgo   <= fast && !rm_off_sim && !r5_off_sim && !r20_off_sim && (op <= OP_SQRT);
`endif
            if (op == OP_TRED) begin
                r_sb     <= 1'b0;
                r_eb     <= 15'h3FFF;
                r_eb_b0  <= 1'b1;
                Y        <= 68'h6487ED5110B4611A6;
                if (xcls_break_sim != 2'd2) { cb_emax, cb_ezero, cb_m63 } <= 3'b001;
            end
            if (start) begin
                busy  <= 1'b1;
                state <= S_SETUP;
            end
        end
        S_SETUP: begin
            r_de    <= s_de;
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
            if (mul1_on) begin
                p0_r    <= mul_p0;
                p1_r    <= mul_p1;
                p2_r    <= mul_p2;
                chunk_r <= mul1_break_sim ? chunk_r : mul_swap ? mx_chunk1 : my_chunk1;
            end
            r_cge   <= add_r[68];
            r_caz   <= add_z;
            { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= 7'd0;
            if (r_op == OP_FROMI) begin
                r_sign <= X[66];
                r_exp  <= 18'sh403E;
                r_de   <= 1'b0;
                state  <= X[66] ? S_NEG : S_NORM;
            end else if ((r_op == OP_FROMF32) || (r_op == OP_FROMF64)) begin
                r_de   <= 1'b0;
                r_sign <= (r_op == OP_FROMF32) ? f32_s : f64_s;
                X      <= (r_op == OP_FROMF32) ? { 1'b0, !cf_ezero, f32_f, 40'd0, 3'b000 }
                                               : { 1'b0, !cf_ezero, f64_f, 11'd0, 3'b000 };
                if (cf_emax) begin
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
                    z_old     <= { 77'd0, s_cun, s_eq, (r16_break_sim == 2'd2) ? !s_lt : s_lt };
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { s_cie, 4'd0, s_cde, 1'b0 };
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= S_IDLE;
                end
            end else if (op_toi) begin
                r_de <= 1'b0;
                if (ca_nan || ca_inf || (ea_eff > 18'sh403E)) begin
                    f_ie  <= 1'b1;
                    r_ovf <= 1'b1;
                    state <= S_TOINT2;
                end else begin
                    r_pc   <= 2'd3;
                    r_dist <= clamp68(e_int);
                    amt_r  <= min15(clamp68(e_int));
                    if (sh_set) X <= rsh_out;
                    state  <= ((ea_eff == 18'sh403E) || sh_set) ? S_RND1 : S_DEN;
                end
            end else if ((r_op == OP_TOF32) || (r_op == OP_TOF64)) begin
                r_de  <= 1'b0;
                r_fmt <= (r_op == OP_TOF32) ? FMT_F32 : FMT_F64;
                if (ca_nan) begin
                    r_exp <= (r_op == OP_TOF32) ? 18'sh000FF : 18'sh007FF;
                    X     <= { 1'b0, sig_a | SIG_QNAN, 3'b000 };
                    f_ie  <= ca_snan;
                    state <= S_OUT;
                end else if (ca_inf || ca_zero) begin
                    r_exp <= !ca_inf ? 18'sd0 : (r_op == OP_TOF32) ? 18'sh000FF : 18'sh007FF;
                    state <= S_OUT;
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
                        r_sub  <= (r_sign != sb_eff);
                        r_sign <= e_ge ? r_sign : sb_eff;
                        r_exp  <= e_ge ? ea_eff : eb_eff;
                        X      <= e_ge ? X : Y;
                        Y      <= sh_set ? rsh_out : e_ge ? Y : X;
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
                            if (mul_swap && !mswap_break_sim) Y <= X;
                            acc     <= 80'd0;
                            mul_stk <= 1'b0;
                            if (mul1_on && !m27_ok) begin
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
                                state   <= m27_ok ? S_M27 : S_MUL;
                            end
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
                        r_exp <= ca_zero ? 18'sd0 : 18'sh07FFF;
                        state <= S_OUT;
                    end else if (r_sign) begin
                        r_exp <= 18'sh07FFF;
                        X     <= { 1'b0, SIG_QNAN, 3'b000 };
                        f_ie  <= 1'b1;
                        state <= S_OUT;
                    end else if (X[66]) begin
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
                    if ((ca_zero && cb_inf && !r_sb) || (ca_inf && cb_inf && r_sb)) begin
                        r_sign <= 1'b1;
                        r_exp  <= 18'sh07FFF;
                        X      <= { 1'b0, SIG_QNAN, 3'b000 };
                        f_ie   <= 1'b1;
                        state  <= S_OUT;
                    end else if (ca_zero || ca_inf) begin
                        r_exp <= ca_inf ? 18'sh07FFF : 18'sd0;
                        f_de  <= s_de;
                        state <= S_OUT;
                    end else if (cb_inf) begin
                        r_exp <= r_sb ? 18'sd0 : 18'sh07FFF;
                        X     <= { 1'b0, r_sb ? 64'd0 : SIG_ONE, 3'b000 };
                        f_de  <= s_de;
                        state <= S_OUT;
                    end else begin
                        r_pc  <= 2'd3;
                        r_exp <= ea_eff + sc_n;
                        state <= S_NORM;
                    end
                end
                OP_PREM, OP_PREM1, OP_TRED: begin
                    if (ca_inf || cb_zero) begin
                        r_sign <= 1'b1;
                        r_exp  <= 18'sh07FFF;
                        X      <= { 1'b0, SIG_QNAN, 3'b000 };
                        f_ie   <= 1'b1;
                        state  <= S_OUT;
                    end else if (ca_zero || cb_inf) begin
                        r_exp <= { 3'd0, r_ea[14:1], (X[66] && !prempd_off_sim) ? r_ea_b0 : r_ea[0] };
                        f_de  <= s_de;
                        r_qv  <= 1'b1;
                        state <= S_OUT;
                    end else begin
                        r_pc  <= 2'd3;
                        r_exp <= ea_eff - eb_eff;
                        r_eb2 <= eb_eff;
                        r_qv  <= 1'b1;
                        state <= S_NORMA;
                    end
                end
                OP_XTRACT: begin
                    if (ca_zero) begin
                        r_exp <= 18'sd0;
                        f_ze  <= 1'b1;
                        state <= S_OUT;
                    end else if (ca_inf) begin
                        r_exp <= 18'sh07FFF;
                        state <= S_OUT;
                    end else begin
                        r_exp <= ea_eff;
                        state <= S_NORM;
                    end
                end
                default: begin
                    if (ca_inf || ca_zero || (ea_eff >= 18'sh403E)) begin
                        r_exp <= { 3'd0, r_ea };
                        state <= S_OUT;
                    end else begin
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
            Y      <= rsh_out;
            r_dist <= rsh_left;
            amt_r  <= min15(rsh_left);
            if (rsh_last) state <= S_ADD;
        end
        S_ADD: begin
            X <= add_r[67:0];
            if (r_sub && !add_r[68]) state <= S_ADDNEG;
            else if (r16_off_sim) state <= S_NORM;
            else if (add_r[67]) begin
                X     <= { 1'b0, add_r[67:2], add_r[1] | add_r[0] };
                r_exp <= r_exp + ((r16_break_sim == 2'd1) ? 18'sd0 : 18'sd1);
                state <= S_RND1;
            end else if (add_r[66]) state <= S_RND1;
            else state <= S_NORM;
        end
        S_ADDNEG: begin
            X      <= add_r[67:0];
            r_sign <= !r_sign;
            state  <= S_NORM;
        end
        S_NORM: begin
            if (X[67]) begin
                X     <= { 1'b0, X[67:2], X[1] | X[0] };
                r_exp <= r_exp + 18'sd1;
                state <= S_RND1;
            end else if (X == 68'd0) begin
                r_sign <= r_sub ? (r_rc == 2'd1) : r_sign;
                r_exp  <= 18'sd0;
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 4'd0, r_pe1, r_de, r_c1 };
                if (r17_off_sim) state <= S_OUT;
                else begin
                    z_old     <= pk;
                    f_q   <= op_prem ? { r_qv, r_c2, Q[2:0] } : 5'd0;
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= S_IDLE;
                end
            end else if (X[66]) begin
                if (norm_round) state <= S_RND1;
                else begin
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 4'd0, r_pe1, r_de, r_c1 };
                    if (r_op == OP_XTRACT) begin
                        zexp  <= r_exp[15:0] - 16'h3FFF;
                        r_exp <= 18'sh03FFF;
                    end
                    if (r17_off_sim) state <= S_OUT;
                    else begin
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
                    if (norm_round) state <= S_RND1;
                    else if (r_op != OP_XTRACT) begin
                        { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { 4'd0, r_pe1, r_de, r_c1 };
                        z_old     <= pk;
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
                if (acc[79]) begin
                    X <= { 1'b0, acc[79:16], acc[15], (acc[14:0] != 15'd0) || mul_stk, 1'b0 };
                end else begin
                    X     <= { 1'b0, acc[78:15], acc[14], (acc[13:0] != 14'd0) || mul_stk, 1'b0 };
                    r_exp <= r_exp - 18'sd1;
                end
            end else if (mul_acc[79]) begin
                X <= { 1'b0, mul_acc[79:16], mul_acc[15], (mul_acc[14:0] != 15'd0) || me_stk, 1'b0 };
            end else begin
                X     <= { 1'b0, mul_acc[78:15], mul_acc[14], (mul_acc[13:0] != 14'd0) || me_stk, 1'b0 };
                r_exp <= r_exp - 18'sd1;
            end
            state <= S_RND1;
        end
        S_M27: begin
            if (p27_r[53]) X <= { 1'b0, p27_r, 13'd0 };
            else begin
                X     <= { 1'b0, p27_r[52:0], 14'd0 };
                r_exp <= r_exp - (m27_break_sim ? 18'sd0 : 18'sd1);
            end
            state <= S_RND1;
        end
        S_DIVSET: begin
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
            end else if (count == r11_last) state <= S_DIV_END;
        end
        S_PREMSET: begin
            count <= 7'd0;
            if (r_exp < 18'sd0) begin
                if (prem1 && (r_exp == -18'sd1)) begin
                    R     <= { 1'b0, X[67:1] };
                    r_exp <= r_eb2;
                    state <= S_PREM1RND;
                end else begin
                    r_exp <= r_eb2 + r_exp;
                    state <= S_NORM;
                end
            end else begin
                R <= X;
                if (r_exp < 18'sd64) begin
                    r_steps <= r_exp[5:0];
                    r_exp   <= r_eb2;
                end else begin
                    r_steps <= { 1'b1, r_exp[4:0] };
                    r_exp   <= r_eb2 + r_exp - $signed({ 12'd0, 1'b1, r_exp[4:0] });
                    r_c2    <= 1'b1;
                end
                state <= S_DIV;
            end
        end
        S_PREM_END: begin
            if (prem1 && !r_c2) begin
                R     <= { 1'b0, R[67:1] };
                state <= S_PREM1RND;
            end else begin
                X     <= { 1'b0, R[67:1] };
                state <= S_NORM;
            end
        end
        S_PREM1RND: begin
            if (add_r[68] && !(add_z && !Q[0])) state <= S_PREM1SUB;
            else begin
                X     <= R;
                state <= S_NORM;
            end
        end
        S_PREM1SUB: begin
            X      <= add_r[67:0];
            r_sign <= !r_sign;
            Q      <= Q + 65'd1;
            state  <= S_NORM;
        end
        S_DIV_END, S_SQRT_END: begin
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
            if (e[0]) r_exp <= ((e - 18'sd1) >>> 1) + 18'sh3FFF;
            else begin
                r_exp <= (e >>> 1) + 18'sh3FFF;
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
            if (count == r11_last) state <= S_SQRT_END;
        end
        S_DEN: begin
            X      <= rsh_out;
            r_dist <= rsh_left;
            amt_r  <= min15(rsh_left);
            if (rsh_last) state <= S_RND1;
        end
        S_RND1: begin
`ifdef P2I_CORE_FAST
            R     <= rm_sum;
`else
            R     <= add_r[67:0];
`endif
            r_rnz <= x_rnz;
            r_tie <= x_tie;
            r_c1r <= x_c1;
`ifdef P2I_CORE_FAST
            if (rm_go) begin
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= fl_n;
                z_old     <= z_n;
                f_q   <= 5'd0;
                busy  <= 1'b0;
                done  <= 1'b1;
                state <= S_IDLE;
            end else begin
`endif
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
                X     <= { 1'b0, r_sigf, 3'b000 };
                r_pe1 <= r_rnz;
                r_c1  <= r_c1r;
                if (t1_go) begin
                    r_ovf <= t1_ovf;
                    z_old     <= { 16'd0, t1_ovf ? int_indef(r_op) :
                                      (r_sign && !t1_break_sim) ? add_r[66:3] : r_sigf };
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= t1_ovf ? 7'b1000000 : { 4'd0, r_rnz, 1'b0, r_c1r };
                    busy  <= 1'b0;
                    done  <= 1'b1;
                    state <= S_IDLE;
                end else if (is_toi) state <= S_TOINT;
                else begin
                    r_exp   <= 18'sh403E;
                    r_pass2 <= 1'b1;
                    lz_ok   <= 1'b0;
                    state   <= S_NORM;
                end
            end else if (r_den) begin
                r_exp <= { 17'd0, R[66] };
                X     <= { 1'b0, r_sigf, 3'b000 };
                { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <=
                    { r_ie, r_ze, 1'b0, r_um ? (r_tiny && r_rnz) : r_tiny, r_rnz, r_de, r_c1r };
                state <= S_OUT;
            end else if ((r_exp <= 18'sd0) && now_tiny) begin
                if (wrap_ok && !r_um && (e_after + 18'sh06000 <= 18'sd0)) begin
                    r_exp <= 18'sd0;
                    X     <= 68'd0;
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b0, 1'b1, 1'b1, r_de, 1'b0 };
                    state <= S_OUT;
                end else if (wrap_ok && !r_um) begin
                    r_exp <= e_after + 18'sh06000;
                    X     <= { 1'b0, r_sigf, 3'b000 };
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b0, 1'b1, r_rnz, r_de, r_c1r };
                    state <= S_OUT;
                end else if ((r_fmt != FMT_EXT) && !r_um) begin
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b0, 1'b1, 1'b0, r_de, 1'b0 };
                    state <= S_OUT;
                end else begin
                    r_tiny <= 1'b1;
                    r_den  <= 1'b1;
                    r_dist <= den_dist;
                    amt_r  <= min15(den_dist);
                    state  <= S_DEN;
                end
            end else if (e_after > r_emax) begin
                if (wrap_ok && !r_om && (e_after - 18'sh06000 > 18'sh07FFE)) begin
                    r_exp <= 18'sh07FFF;
                    X     <= { 1'b0, SIG_ONE, 3'b000 };
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b1, 1'b0, 1'b1, r_de, 1'b1 };
                end else if (wrap_ok && !r_om) begin
                    r_exp <= e_after - 18'sh06000;
                    X     <= { 1'b0, r_sigf, 3'b000 };
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b1, 1'b0, r_rnz, r_de, r_c1r };
                end else if ((r_fmt != FMT_EXT) && !r_om) begin
                    { f_ie, f_ze, f_oe, f_ue, f_pe, f_de, f_c1 } <= { r_ie, r_ze, 1'b1, 1'b0, 1'b0, r_de, 1'b0 };
                end else begin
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
            X     <= { 1'b0, add_r[66:3], 3'b000 };
            state <= S_NORM;
        end
        S_TOINT: begin
            r_ovf <= toi_ovf;
            if (r_sign) X <= { 1'b0, add_r[66:3], 3'b000 };
            if (r16_off_sim) state <= S_TOINT2;
            else begin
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
            z_old     <= pk;
            f_q   <= op_prem ? { r_qv, r_c2, Q[2:0] } : 5'd0;
            busy  <= 1'b0;
            done  <= 1'b1;
            state <= S_IDLE;
        end
        default: state <= S_IDLE;
        endcase
        if (abort) begin
            state <= S_IDLE;
            busy  <= 1'b0;
            done  <= 1'b0;
        end
    end
end
localparam [1:0] npk_break_sim = 2'd0;
wire [67:0] nk_x   = lsh_in << ((npk_break_sim == 2'd1) ? 4'd0 : lsh_f);
wire zs_nrm = (state == S_NORM);
wire zs_rnd = (state == S_RND1) || ((state == S_RND2) && !is_toi);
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
`ifdef P2I_CORE_FAST
`endif
`ifdef P2I_CORE_FAST
localparam p3ok_break_sim = 1'b0;
wire p3_na = ((ea[14:12] == 3'd3) || (ea[14:12] == 3'd4)) && ma[63];
wire p3_za = (ea == 15'd0) && (ma == 64'd0);
wire p3_nb = ((eb[14:12] == 3'd3) || (eb[14:12] == 3'd4)) && mb[63];
wire p3_zb = (eb == 15'd0) && (mb == 64'd0);
assign p3ok_now = (op <= OP_DIV) && !de_in && (p3_na || p3_za || p3ok_break_sim) &&
                  (p3_nb || (p3_zb && (op != OP_DIV)) || p3ok_break_sim);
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
`else
assign p3ok     = 1'b0;
assign p3ok_now = 1'b0;
`endif
endmodule
// synthesis translate_on
