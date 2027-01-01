// fpu_core: control unit of the x87 FPU (P2i Lab, option C).
//
// Register stack, control, status and tag words, instruction and operand pointers,
// and the sequencing of the x87 instructions on fpu_arith. The CPU (the CMD_fpu loop
// of ao486) sends each x87 instruction with cmd_valid, then the memory operand in
// units of 2 or 4 bytes (4 with a 32-bit operand size while 4 or more bytes remain,
// else 2): load units on ld_*, store units on st_*. The CPU sends a waiting
// instruction only when no unmasked exception is pending (es = 0; else #MF or FERR#),
// and transfers the whole operand once it has started (it probes the operand first).
//
// Behaviour follows the Intel 486 manual and, where the manual says reserved or
// undefined, a real x87 (Intel Core i5-13400F: programs x87probe*.c, and x87seq.c with
// tb_fpu_core.cpp, which compares every implemented instruction step by step):
//   - the 486 keeps only empty / non-empty per register; FSTENV and FSAVE compute
//     the tags from the contents (zero 01; denormal, pseudo-denormal, unnormal,
//     NaN, infinity 10; normal 00);
//   - CW reads back as (value & 1F3Fh) | 0040h; FINIT: CW 037Fh, SW 0, TW FFFFh,
//     pointers 0 (the 486, unlike the 387, clears them);
//   - C0, C2, C3 keep their values unless the instruction defines them (arithmetic
//     and FCLEX keep them); FFREE, FFREEP clear C1 (a real x87; the manual: undefined);
//   - stack overflow (push onto a full register): IE, SF, C1 = 1; masked, the
//     indefinite FFFF C000000000000000 is pushed; unmasked, nothing changes;
//   - stack underflow (empty source): IE, SF, C1 = 0; masked, the destination gets
//     the indefinite (a store stores the indefinite of its format) and the pops are
//     done; unmasked, nothing is written or popped. FLD ST(i) checks its source
//     before the push (an empty ST(i) with a full ST(7): underflow, C1 = 0);
//   - IE, ZE or DE unmasked: the instruction stops before its result (nothing
//     written or popped), that flag alone, C1 = 0; OE / UE unmasked: fpu_arith
//     returns the exponent-wrapped result for a register, a store stores nothing and
//     does not pop;
//   - compares (FCOM, FUCOM, FTST, FICOM and their pops): C3 C2 C0 are set even when
//     the exception is unmasked: unordered (111) for a stack fault, a NaN or an
//     invalid operand (486 manual 26-83, 26-144, and a real x87), C1 = 0; IE or DE
//     unmasked: no pop;
//   - a memory operand of an arithmetic instruction is converted without quieting
//     a signaling NaN (the x87 NaN rules then apply to it); a denormal m32 / m64
//     operand gives DE by the rules of fpu_arith (none with a NaN, an invalid
//     operand or a division by zero, as a real x87);
//   - FLD m32 / m64 of a denormal with DE unmasked: the value is pushed all the same
//     (fldde, 2026-12-23: so does an x87 of today, and Linux's emulator, which was
//     compared with real 80486s; the 486 manual, 16.2.4 and 19, says of any denormal
//     operand that the stack stays as it was). +p2i_fldde_off: nothing pushed, as before;
//   - D9 D8+i (FSTP1, undocumented): FSTP ST(i) without the stack underflow check, an
//     empty ST(0) is only popped (a real x87); the other aliases behave as named;
//   - FLD ST(i), FST ST(i), FXCH, FCHS, FABS copy NaNs as they are (no IE);
//   - FXAM of an empty register: C3 C2 C0 = 1 0 1, C1 = sign of the old contents;
//   - constants rounded with RC, without PE or C1;
//   - FNSTENV stores the CW, then masks all exceptions; FRSTOR and FLDENV recompute
//     ES and B from the flags and the masks; the reserved halves of the 32-bit
//     formats are stored as FFFFh; pointer fields that a format does not hold load
//     as 0;
//   - FPREM, FPREM1: a partial remainder (exponent difference D >= 64) takes
//     N = 32 + (D mod 32) quotient bits (the manual: between 32 and 63) and sets C2 = 1,
//     C0 = C1 = C3 = 0; complete: C2 = 0, C0 C3 C1 = Q2 Q1 Q0; a NaN, an invalid
//     operand or a stack fault: C1 = C2 = 0, C0 and C3 kept (a real x87);
//   - FSCALE: the factor is chopped; a factor 0 still normalizes a pseudo-denormal and,
//     UE unmasked, wraps a denormal; an unmasked overflow or underflow that the 24576
//     wrap cannot bring into range gives infinity (OE, PE, C1 = 1) or zero (UE, PE),
//     whatever RC (a real x87);
//   - FBLD takes the invalid digits A-F as 10-15 (sum of digit x 10^k, as a real x87);
//     FBSTP rounds with RC (as FISTP m64), then stores 18 digits or, for 10^18 and
//     more, the indefinite with IE;
//   - the transcendental instructions (FSIN, FCOS, FSINCOS, FPTAN, FPATAN, F2XM1, FYL2X,
//     FYL2XP1) run a microcode (fpu_micro.py: fpu_ucode.vh, fpu_const.vh) of fpu_arith
//     operations: reduction by the 486's 66-bit pi/2 (TRED), tables and short polynomials,
//     a relative error below 2^-62 as the 486 manual guarantees (about 2.6 ulp at most;
//     within 3 ulp of a real x87, which rounds them almost exactly); the final rounding
//     follows RC, PC never applies. As a real x87: |x| >= 2^63 sets C2 and changes
//     nothing; F2XM1 outside [-1, 1] and FYL2XP1 for x <= -1 return the operand with PE;
//     FYL2XP1 computes beyond its documented range; PE is set for every computed result
//     (also 2^1 - 1, log2 of a power of 2), except y log2(1) and 0 x log2(1 + x); UE for a
//     tiny result.
//
// Durations (486 manual, table 10.3 "Floating Point Clock Count Summary", cache hit): each
// instruction lasts its 486 clock count, counted in half 486 clocks from the command at the
// rate t_rate (65536 x 2 / K for K CPU cycles per 486 clock; ao486 runs integer code at about
// 3 cycles per 486 clock: sim/p2i_verilator/kbench.py). The FPU computes at its own speed,
// then waits for the end of the 486 duration (an instruction it cannot finish in time just
// takes longer). The CPU may go on before the end: hold falls once the memory operand is
// transferred and only the "Concurrent Execution" part of the instruction remains (the 486
// overlaps it with integer instructions; the next FPU instruction waits for cmd_ready). ES
// (FERR#) shows a new unmasked exception at the end of the instruction. The counts:
//   - the "Avg" column where the table gives a range without a rule, to half a clock;
//   - FST / FSTP m32 of a zero: 27, m64: 26 (notes 1, 2);
//   - FDIV, FDIVR, FIDIV, FIDIVR: 36 clocks less with PC = 24 bits, 11 with PC = 53 (note 3),
//     taken from the concurrent part;
//   - FNINIT, FNCLEX, FNSTENV, FNSAVE: 17 more, FNSTSW, FNSTCW: 16 more, when an unmasked
//     exception is pending (notes 4, 5);
//   - FLDENV, FNSTENV, FRSTOR, FNSAVE: the protected-mode or the real / V86 count (cmd_pm);
//   - FSIN, FCOS, FSINCOS, FPTAN with |x| > pi/4: n clocks more (note 7), n = the number of
//     quotient bits of |x| / (pi/4) (at most 64 below 2^63). The note's "n = operand / (pi/4)"
//     cannot be read as a count of pi/4 steps (FSIN of 10^18 would last years); the 486
//     reduces by remainder steps of about one quotient bit per clock (FPREM: 70 to 138
//     clocks for up to 64 bits; the 387 manual: "up to 76 additional clocks");
//   - FPREM: 70 + 17q/16 clocks, FPREM1: 72 + 95q/64, for the q quotient bits of the step
//     (q = D + 1 for an exponent difference D < 64, 32 + D mod 32 for a partial remainder,
//     0 for D < 0 or special operands): the table's range (70-138, 72-167) spread linearly
//     over q;
//   - the undocumented aliases as the instruction they alias, FNENI / FNDISI / FNSETPM and
//     the reserved encodings as FNOP; the "Penalty if Cache Miss" column belongs to the CPU's
//     memory timing.
// With the integer pacer (pace486, P2i Lab): the instruction's prefix bytes and the index
// register of its address (assumption 5) add their clocks to its duration (cmd_extra).
//
// The 486 timeline of x87 code (z486 R14), in 486 clocks on the 486's own schedule:
//   - tau: where the CPU is (when its next instruction issues), E: when the FPU finishes its
//     last instruction. An integer instruction of c clocks: tau += c (the FPU goes on: E stays).
//   - an x87 instruction (duration N, its "Concurrent Execution" part C, hold H = N - C; table
//     10.3): the FPU starts it at S = max(tau, E) (the CPU waits for a busy FPU: S - tau), the
//     CPU is held until S + H, the FPU ends at E = S + N (the integer instructions after it run
//     during its last C clocks; the next x87 instruction waits for E).
//   - FWAIT, and FNSTSW AX / FNSTSW m16 / FNSTCW m16 (z486 reads the words without a command):
//     tau = max(tau, E) + their own clocks.
// In z486, wall time t: the pacer's debt D gives the CPU's place on that schedule, tau = t + D;
// a credit unit (D < 0, 1/65536 half clock) is time the CPU is behind its 486 schedule. It is
// created when the CPU takes longer than the 486 clocks of its instructions, and by the release
// overshoot (t_over); it is consumed by catching up (instructions charged while the CPU runs
// unheld), by the start of an x87 instruction (c_take, below), by a synchronization with the
// FPU (absorbed: time a 486 CPU spends waiting for its FPU), and at the floor of the pacer.
// This FPU keeps E on the wall-time axis, on the 486 schedule: an instruction's duration counts
// from S in wall time, and t_idle is t - E while the FPU is idle (or late: busy beyond E).
//   - command: S = max(tau, E) = t - min(credit, t_idle); the duration starts c_take =
//     min(credit, t_idle) before the command (t_idle when the command waited for this FPU: the
//     CPU was at E then). The CPU's credit beyond t_idle is time that 486 waited for its FPU:
//     the pacer absorbs all of it at the command (t_take_v; no time counted from the command
//     on), the FPU's hold (hold: the CPU held, the pacer frozen) covers S to S + H. The pacer
//     keeps the clocks of the instructions that the CPU issued while the command waited apart
//     (pace486 acc): they come after S + H, so neither absorbed nor offered to c_take.
//   - release: the CPU goes on t_over after S + H (the cycle's fraction; the time an operand
//     transfer or a result took beyond the hold; c_take - H when the credit covered the hold;
//     for a store, held to its last unit, counted in the cycle after its end): the pacer gets
//     it back as credit, the CPU is that far behind S + H.
//   - FWAIT and the status reads: the pacer limits the credit to t_idle (t_lim; 0 while the FPU
//     is busy within its duration, and the CPU waits for E with the pacer frozen). After any
//     wait for BUSY# (FWAIT, a status read, an ESC instruction) the part of the cycle past E
//     is given back (t_ecross).
// The FPU computes faster than the 486 counts at the 486 rates (else the instruction is late:
// the CPU waits for it with the pacer counting, and E stays the 486 end). An instruction is
// thus never shorter than its 486 count from max(its issue, the end of the previous one).
// Before R14 the pacer kept the credit beyond t_idle, FWAIT kept the credit, and t_idle and the
// credit stopped at 8 clocks: on the bench at the 486DX2-66 rate a loop "FMUL ST,ST(1); FWAIT;
// INC AX; LOOP" ran 22 clocks per pass for 26 (the credit of a slow stretch before it, about
// 106 clocks, let every FMUL start 8 clocks before its command).
// The transcendental instructions are abandoned for an interrupt (note 6: "The INT pin is
// polled several times while this instruction is executing"; 486 manual 25.1: "can be
// aborted at certain checkpoints during execution if an INTR is pending"): with abort_req,
// at the next micro-instruction, with nothing changed but the instruction pointers (the CPU
// runs the instruction again after the interrupt). Their results are written about a clock
// before the end of the 486 duration, so that they can be abandoned until then.

module fpu_core (
    input             clk,
    input             rst_n,

    // instruction
    input             cmd_valid,      // one cycle, when cmd_ready
    input             cmd_may,        // P2i Lab (p3drop): the same without the CPU's late "it is dropped" (p3s_take alone reads it)
    output            cmd_ready,      // idle (R19: or in a last state that takes the next command)
    output            cmd_idle,       // z486 (R19): idle
    input      [10:0] cmd_fop,        // { ESC opcode bits 2:0, ModR/M }
    input             cmd_o32,        // 32-bit operand size (memory units, FSTENV/FSAVE format)
    input             cmd_pm,         // protected mode: protected FSTENV/FSAVE format (else real/V86)
    input      [15:0] cmd_cs,         // instruction pointer (FIP): selector, offset of the
    input      [31:0] cmd_ip,         //   instruction's first byte (prefixes included)
    input      [15:0] cmd_ds,         // operand pointer (FDP): selector, offset
    input      [31:0] cmd_dp,
    input      [2:0]  cmd_extra,      // 486 clocks before the instruction: its prefix bytes and the
                                     // index register of its address (assumption 5), from the pacer
    input             cmd_spec,       // z486: a memory store started ahead of the CPU's check of its
                                      // destination: no flag, no result, no pop before spec_go
    input             spec_go,        // ...the destination is checked (held to the end of the store)
    output            spec_res,       // P2i Lab (umx2): ...such a store waits for spec_go with its result
    output            spec_stop,      //   ...and its write-back would stop it (an unmasked exception)
    output            spec_sx,        // P2i Lab (strel): the FPU is in a state that holds a store's result
    output            spec_sa,        //   ...; it runs a store started ahead, and no error was pending as that started
    output            st_pre,         // P2i Lab (st4): the image of a data store is worked out in this cycle
                                      //   (S_RD0W): st_valid in the next one, once its destination is checked
    output            p3_safe,        // P2i Lab (umx3, the Fast core): the instruction running (an
                                      //   arithmetic one; umx5: FLD ST(i), FXCH) can raise no unmasked
                                      //   exception (ES stays as it is)
    output            p3_res0,        // P2i Lab (umx3s): ...its result is ST(0) once it is over, with
                                      //   OM and UM masked (a float store of ST(0) can then raise none)
    output            p3_push_ok,     // P2i Lab (umx6): ...an arithmetic one, and a push right after it
                                      //   finds its register empty (no stack overflow)
    input             cmd_u6,         // P2i Lab (umx6, simulation check only): the command is an FLD
                                      //   that x87_control found safe (UMX6-CHECK below)
    input             cmd_u10,        // P2i Lab (umx10): the command is an FLD m32 / m64 from the direct
                                      //   queue whose operand is a normal number or a zero
    input      [4:0]  cmd_k,          // P2i Lab (fopx): the command is {FLD ST(i), FXCH ST(i), FSTP1 (D9 D8+i),
                                      //   another store to a register, a constant}
    output            p3s_take,       // P2i Lab (umx11): the command taken in this cycle is found safe
                                      //   at its command (p3s_n)
    input             cmd_ld,         // z486 (R15): the command brings its whole memory operand (a
    input      [79:0] cmd_opnd,       //   load or FLDCW from x87_control's direct queue), top-aligned
                                      //   as the units leave it in obuf (m32 79:48, m64 79:16, m80
                                      //   79:0, FLDCW 79:64); no unit follows

    // memory operand
    input             ld_valid,       // a load unit (the low 2 or 4 bytes of ld_data)
    input      [31:0] ld_data,
    output            ld_ready,       // the FPU takes load units
    output            st_valid,       // a store unit is ready on st_data
    output            st_vdat,        // P2i Lab (stvd): the same for a data store alone (not an environment's image)
    output     [31:0] st_data,
    output            st_skip,        // with st_valid: do not write this unit (stopped store)
    input             st_ack,         // the CPU took the store unit

    // status
    output     [15:0] sw,             // status word
    output     [15:0] cw_out,         // control word (what FNSTCW stores)
    output            cw_msk,         // P2i Lab (esreg): its six masks are all set
    output            es,             // unmasked exception pending (FERR#, #MF); while busy, its
                                      // value when the instruction started
    output            es_h,           // P2i Lab (rdylast): that value alone (es while busy; sw[7] is es while idle)
    output            busy,

    // 486 durations
    input      [16:0] t_rate,         // half 486 clocks per cycle x 65536 (65536 x 2 / K for K
                                      // cycles per 486 clock); 0: no 486 durations
    input      [24:0] t_credit,       // time the CPU is behind the 486 schedule (the pacer's credit,
                                      // 1/65536 half clocks, at most 256 half clocks)
    output reg [24:0] t_take,         // the part of it by which the instruction started earlier
    output reg        t_take_v,       // a command taken with 486 durations (the cycle after it):
                                      // the pacer absorbs its credit (header)
    output reg [24:0] t_over,         // the time by which the CPU's release overshot the hold
    output reg        t_over_v,       // part of the duration, for the pacer's credit
    output     [24:0] t_lim,          // the credit the CPU may keep at an FWAIT or a status read
    output            t_lim_grow,     // (t_idle), and it grows by t_rate in this cycle
    output reg        t_ecross,       // the duration ended in the cycle before: t_lim is the part
                                      // of that cycle past its end
    output            late,           // busy beyond the 486 duration of the instruction
    output            hold,           // the CPU waits for this instruction (low: idle, or only the
                                      // concurrent part is left)
    input             xfer_cancel,    // abandon the memory operand in transfer (the CPU took a fault
                                      // or an interrupt): a load whose units are expected, or a store
                                      // whose units are not all taken, ends with no result and no pop
    input             xfer_cancel_st, // P2i Lab (poplim): the same for a store whose units leave (S_STOUT), without the segment's limit check
    input             abort_req,      // abandon a transcendental instruction (interrupt)
    output            aborted,        // the last instruction was abandoned (until the next command)
    // P2i Lab (mcnt; xcnt in x87_control, which had its own of each): the command taken last and its transfer
    output reg [10:0] i_fop,
    output reg  [4:0] x_left,         // units still to come or to go,
    output reg        x_tail          // ...the last one is a word
);

// fpu_decode classes and memory formats
localparam [3:0] CLS_NOP = 4'd0, CLS_ARITH = 4'd1, CLS_CMP = 4'd2, CLS_LOAD = 4'd3, CLS_CONST = 4'd4,
                 CLS_STORE = 4'd5, CLS_XCH = 4'd6, CLS_FREE = 4'd7, CLS_UNARY = 4'd8,
                 CLS_BINARY = 4'd9, CLS_STACK = 4'd10, CLS_CTRL = 4'd11;
localparam [2:0] MF_NONE = 3'd0, MF_F32 = 3'd1, MF_F64 = 3'd2, MF_F80 = 3'd3, MF_I16 = 3'd4,
                 MF_I32 = 3'd5, MF_I64 = 3'd6, MF_BCD = 3'd7;
// fpu_arith operations
localparam [4:0] A_ADD = 5'd0, A_SUB = 5'd1, A_MUL = 5'd2, A_DIV = 5'd3, A_SQRT = 5'd4, A_RNDINT = 5'd5,
                 A_TOI16 = 5'd6, A_TOI32 = 5'd7, A_TOI64 = 5'd8, A_FROMI = 5'd9, A_FROMF32 = 5'd10,
                 A_FROMF64 = 5'd11, A_TOF32 = 5'd12, A_TOF64 = 5'd13, A_CMP = 5'd14, A_UCMP = 5'd15,
                 A_SCALE = 5'd16, A_PREM = 5'd17, A_PREM1 = 5'd18, A_XTRACT = 5'd19,
                 A_TOIU = 5'd24;             // P2i Lab (bcd3): TOI64 for FBSTP, the magnitude alone

localparam [79:0] INDEF = { 16'hFFFF, 64'hC000000000000000 };   // QNaN floating-point indefinite
// M5 (area, P2i Lab): the register file's write data (ram_wd) is chosen at the end of the main state
// machine block from one small multiplexer: each write site there picks its source (wd_pick; WD_ST0S
// is ST(0) with the sign wd_sgn, WD_FRS FRSTOR's register with its top byte wd_b) instead of writing
// ram_wd itself (a 47-input multiplexer over the states and conditions). The sources there are the
// same as at the sites (registers and wires; the nonblocking writes of this cycle land after it).
localparam [3:0] WD_NONE = 4'd0, WD_INDEF = 4'd1, WD_NZERO = 4'd2, WD_MINF = 4'd3, WD_PINF = 4'd4,
                 WD_AZ = 4'd5, WD_RAMQ = 4'd6, WD_OPB = 4'd7, WD_ST0 = 4'd8, WD_ST0S = 4'd9,
                 WD_FLD = 4'd10, WD_KONST = 4'd11, WD_FRS = 4'd12, WD_RAMQ2 = 4'd13;
// M6: the same for opb (OP_) and obuf (OB_): the write chosen in the cycle
localparam [3:0] OP_NONE = 4'd0, OP_FCV = 4'd1, OP_ZERO = 4'd2, OP_BCDS = 4'd3, OP_NZERO = 4'd4,
                 OP_AZ = 4'd5, OP_RAMQ = 4'd6, OP_INDEF = 4'd7, OP_SHL = 4'd8, OP_BYTE = 4'd9;
localparam [3:0] OB_NONE = 4'd0, OB_SHIFT = 4'd1, OB_CMD = 4'd2, OB_CW = 4'd3, OB_SW = 4'd4,
                 OB_STX = 4'd5, OB_INDM = 4'd6, OB_ST0 = 4'd7, OB_INDEF = 4'd8, OB_AZ = 4'd9,
                 OB_ZERO = 4'd10, OB_BCD = 4'd11, OB_BCDL = 4'd12;
// +p2i_m5_break, a broken version for the checks: WD_ST0S keeps ST(0)'s sign (FCHS, FABS and the
// microcode's sign moves lost)
reg m5_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_m5_break")) m5_break_sim = 1'b1;
// synthesis translate_on
// +p2i_m6_break=1 / =2, broken versions for the checks: OB_CMD keeps obuf (the operand a command
// brings with cmd_ld lost) / OP_RAMQ keeps opb (ST(i) and the microcode's operands lost)
reg [1:0] m6_break_sim = 2'd0;
// synthesis translate_off
integer m6_pa;
initial if ($value$plusargs("p2i_m6_break=%d", m6_pa)) m6_break_sim = m6_pa[1:0];
// synthesis translate_on
// P2i Lab (eoutq, timing only, 2026-12-17; S_EOUT below): +p2i_eoutq_break (simulation only, a broken version for the check
// "P2I EOUTQ"): the odd registers of FNSAVE's image are not read.
reg eoutq_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_eoutq_break")) eoutq_break_sim = 1'b1;
reg [79:0] p2i_eoutq_ref;
integer    p2i_eoutq_n = 0;
final if (p2i_eoutq_n != 0) $display("[fpu_core] eoutq coverage: %0d registers of an image", p2i_eoutq_n);
// synthesis translate_on

localparam [4:0] S_IDLE   = 5'd0;
localparam [4:0] S_DEC    = 5'd1;   // dispatch
localparam [4:0] S_LDIN   = 5'd2;   // receive the memory operand (up to 10 bytes)
localparam [4:0] S_CVT    = 5'd3;   // convert it (fpu_arith)
localparam [4:0] S_CVTW   = 5'd4;
localparam [4:0] S_RD0    = 5'd5;   // read ST(0)
localparam [4:0] S_RD0W   = 5'd6;   // ST(0) ready; read ST(i)
localparam [4:0] S_RDIW   = 5'd7;   // ST(i) ready
localparam [4:0] S_EXEC   = 5'd8;   // run the instruction
localparam [4:0] S_OPW    = 5'd9;   // wait for fpu_arith
localparam [4:0] S_WB     = 5'd10;  // results, flags, pops
localparam [4:0] S_STOUT  = 5'd11;  // send the store units
localparam [4:0] S_XCH2   = 5'd12;  // FXCH: second register write
localparam [4:0] S_TAGS   = 5'd13;  // FSTENV / FSAVE: read the registers for the tag word
localparam [4:0] S_EOUT   = 5'd14;  // FSTENV / FSAVE: produce the image, a byte per cycle
localparam [4:0] S_EIN    = 5'd15;  // FLDENV / FRSTOR: consume the image, a byte per cycle
localparam [4:0] S_FIN    = 5'd16;  // end of the instruction
localparam [4:0] S_BCDLD  = 5'd17;  // FBLD: the digits into a binary integer (x 10 + digit)
localparam [4:0] S_BCDST  = 5'd18;  // FBSTP: magnitude, range, binary to 18 digits
localparam [4:0] S_XT2    = 5'd19;  // FXTRACT: the exponent part (FILD of the exponent)
localparam [4:0] S_XT3    = 5'd20;  // FXTRACT: push the significand part
// microcode of the transcendental instructions (fpu_micro.py: fpu_ucode.vh, fpu_const.vh)
localparam [4:0] S_MCF    = 5'd21;  // fetch the micro-instruction at upc
localparam [4:0] S_MCD    = 5'd22;  // decode; control micro-instructions run here; read A
localparam [4:0] S_MCA    = 5'd23;  // A ready; read B
localparam [4:0] S_MCB    = 5'd24;  // B ready
localparam [4:0] S_MCX    = 5'd25;  // run: start fpu_arith, move, test
localparam [4:0] S_MCW    = 5'd26;  // fpu_arith done: write the temporary
localparam [4:0] S_MCE    = 5'd27;  // END: read T7
localparam [4:0] S_MCE2   = 5'd28;  // T7 ready: write it; read T6
localparam [4:0] S_MCE3   = 5'd29;  // T6 ready: push it
localparam [4:0] S_FCVT   = 5'd30;  // m32 / m64 / m80 operand without fpu_arith; ST(0) ready

//------------------------------------------------------------------------------ architectural state

// 0-7: the registers, 8-15: microcode temporaries, 16-255: microcode constants (read only)
reg [79:0] regs [0:255];
`include "fpu_const.vh"                  // the constants (initial block)
reg [7:0]  empty;                    // 1 = empty
reg [2:0]  top;
// R10 (z486, P2i Lab): register renaming for FXCH. The register Rk (RAM address k, 0-7) lives
// in the RAM slot rmap[3k +: 3]; every RAM access to a stack register goes through it (the
// microcode temporaries and constants, addresses 8-255, do not). See the register file below.
reg [23:0] rmap;
reg [15:0] cw;
reg [5:0]  flags;                    // PE UE OE ZE DE IE (bits 5..0)
reg        sf;
reg [3:0]  cc;                       // C3 C2 C1 C0
// P2i Lab (fptr, space only, 2026-12-23): the pointers of the last instruction and of its operand (fcs, fip, fds, fdp, fop: 107 registers) are
// gone. They were loaded from ports tied to 0 or from an image, and left in bytes 12 to 27 of an image only, for which x87_control gives 0
// (tx_entry_data, entries 3 to 6: the CPU stores its own pointers there); nothing else read them.

// P2i Lab (esreg, timing only, 2026-12-17): an unmasked exception is pending, and every exception is masked: two registers written
// with the flags and the masks. They were the first two gates of every way from the x87 into the CPU's stall. Check "P2I ESREG".
// +p2i_esreg_break=1, 2 (simulation only, broken versions for it): the new masks are not seen; the precision mask is not.
(* preserve *) reg es_live_r = 1'b0;
(* preserve *) reg cw_msk_r = 1'b0;
reg [5:0]  flags_n;
// P2i Lab (esgo, timing only, 2026-12-20): A STORE'S FLAGS AND THE CPU'S GO. A store to memory started ahead of its check (i_spec) leaves
// its flags in the clock in which the CPU lets it go (spec_go: its limit, page and branch checks and the processor's stall, the latest
// signal of the x87); they went behind it through the whole choice of the flags, then through es_live_r's six masks: seven gates. Now
// flags_n is what that store leaves if it goes, and the go itself only chooses, last, between that and the flags as they are (fl_keep).
// Check "P2I ESGO MISMATCH" against the former way. +p2i_esgo_break (simulation only, a broken version for it): no store waits.
reg        fl_keep;
reg        esgo_break_sim = 1'b0;
// synthesis translate_off
reg [5:0]  p2i_eg_f;                                     // the flags by the former way
reg        p2i_eg_g;
longint    p2i_eg_n [0:2];
initial begin p2i_eg_n[0] = 0; p2i_eg_n[1] = 0; p2i_eg_n[2] = 0; end
initial if ($test$plusargs("p2i_esgo_break")) esgo_break_sim = 1'b1;
final $display("[fpu_core] esgo coverage: clocks in which a store waits for its check %0d, its flags would change then %0d, flags written with the go %0d",
               p2i_eg_n[0], p2i_eg_n[1], p2i_eg_n[2]);
// synthesis translate_on
reg [15:0] cw_n;
reg [1:0]  esreg_break_sim = 2'd0;
wire es_live = es_live_r;
assign cw_msk = cw_msk_r;
// synthesis translate_off
initial if (!$value$plusargs("p2i_esreg_break=%d", esreg_break_sim)) esreg_break_sim = 2'd0;
integer p2i_esr_n = 0;
always @(posedge clk) if (rst_n) begin
    if ((es_live_r !== (|(flags & ~cw[5:0]))) || (cw_msk_r !== (&cw[5:0])))
        $fatal(1, "P2I ESREG MISMATCH: an error is pending %b, every exception masked %b; flags %b, masks %b", es_live_r, cw_msk_r, flags, cw[5:0]);
    if (es_live_r) p2i_esr_n = p2i_esr_n + 1;
end
final $display("[z486] esreg coverage: clocks with an unmasked exception pending %0d", p2i_esr_n);
// synthesis translate_on
assign sw = { es_live, cc[3], top, cc[2], cc[1], cc[0], es_live, sf, flags };
assign cw_out = cw;

wire im = cw[0], dm = cw[1], zm = cw[2], om = cw[3], um = cw[4];
wire [1:0] pcf = cw[9:8], rcf = cw[11:10];

//------------------------------------------------------------------------------ instruction registers

// the command is decoded when it arrives; the instruction then runs on registered fields
wire [3:0] c_cls, c_sub;
wire [2:0] c_mfmt;
wire       c_dest_sti, c_rev, c_nowait, c_ctrl;
wire [1:0] c_pops;
fpu_decode u_dec (
    .fop(cmd_fop), .cls(c_cls), .sub(c_sub), .mfmt(c_mfmt), .dest_sti(c_dest_sti), .rev(c_rev),
    .pops(c_pops), .nowait(c_nowait), .ctrl(c_ctrl)
);
wire       c_mem = (cmd_fop[7:6] != 2'b11);

// memory operand size in units: double words, the last one a word (c_tail) for m16, m80, a BCD operand, the control and the status word
// P2i Lab (mcnt, space only, 2026-12-23): the bytes of the operand and the bytes transferred so far (7 bits each) went through a subtraction,
// an addition and six compares to say whether units are left (x_none, x_more), whether this one is the last (x_last) and whether it is a
// double word (unit4). x_left counts the units still to come or to go. An operand has at most three (S_LDIN, S_STOUT look at two bits); the
// units of an image are all double words, and its bytes are counted by e_k too (e_end). Check "P2I MCNT": the former counters, in every clock.
// +p2i_x87sp_break=33 (a broken version): the last unit of an m80 is a double word.
reg [4:0] c_units;
reg       c_tail;
always @(*) begin
    c_units = 5'd0; c_tail = 1'b0;
    case (c_mfmt)
    MF_F32, MF_I32: c_units = 5'd1;
    MF_F64, MF_I64: c_units = 5'd2;
    MF_F80, MF_BCD: begin c_units = 5'd3; c_tail = 1'b1; end
    MF_I16:         begin c_units = 5'd1; c_tail = 1'b1; end
    default: ;
    endcase
    if (c_cls == CLS_CTRL)
        case (c_sub)
        4'd2, 4'd3, 4'd4: begin c_units = 5'd1;  c_tail = 1'b1; end     // FLDCW, FNSTCW, FNSTSW m16
        4'd6, 4'd7:       begin c_units = 5'd7;  c_tail = 1'b0; end     // FLDENV, FNSTENV: 28 bytes
        4'd8, 4'd9:       begin c_units = 5'd27; c_tail = 1'b0; end     // FRSTOR, FNSAVE: 108 bytes
        default:          begin c_units = 5'd0;  c_tail = 1'b0; end
        endcase
end
// synthesis translate_off
reg [6:0] c_bytes;                                                       // (P2I MCNT: the former size, in bytes)
always @(*) begin
    case (c_mfmt)
    MF_F32, MF_I32: c_bytes = 7'd4;
    MF_F64, MF_I64: c_bytes = 7'd8;
    MF_F80, MF_BCD: c_bytes = 7'd10;
    MF_I16:         c_bytes = 7'd2;
    default:        c_bytes = 7'd0;
    endcase
    if (c_cls == CLS_CTRL)
        case (c_sub)
        4'd2, 4'd3, 4'd4: c_bytes = 7'd2;
        4'd6, 4'd7:       c_bytes = cmd_o32 ? 7'd28 : 7'd14;
        4'd8, 4'd9:       c_bytes = cmd_o32 ? 7'd108 : 7'd94;
        default:          c_bytes = 7'd0;
        endcase
end
// synthesis translate_on

// Dispatch at the command (z486, P2i Lab): the state that S_DEC would choose, from the command's
// own decode. S_DEC only dispatches these classes, and reads ST(0) (ram_ra = top), which S_IDLE
// does as well: their operand state follows the command at once, one cycle sooner (a memory
// operand with 486 durations: see ld_ready). FNOP, FFREE, FINCSTP, FDECSTP and the control
// instructions keep S_DEC (their work there, and s_fin from the new instruction's duration).
reg [4:0] c_go;
always @(*) begin
    case (c_cls)
    CLS_ARITH, CLS_CMP, CLS_LOAD:              c_go = c_mem ? S_LDIN : S_RD0W;
    CLS_BINARY, CLS_STORE, CLS_XCH, CLS_UNARY: c_go = S_RD0W;
    CLS_CONST:                                 c_go = S_WB;      // no register to read
    default:                                   c_go = S_DEC;
    endcase
end
// R15 (z486, P2i Lab): a command that brings its operand (cmd_ld: a memory load or FLDCW from
// x87_control's direct queue) skips S_LDIN, the cycle per unit of the operand: obuf takes the
// operand with the command, as S_LDIN would leave it, and the instruction goes on in the state
// that follows S_LDIN (FLDCW: S_FIN, which writes the control word and ends it; FLD m32 / m64 /
// m80 write back in S_FCVT). ST(0) is read in the command cycle (ram_ra = top) for S_FCVT,
// forwarded as for S_RD0W.
wire       c_ldcw = (c_cls == CLS_CTRL) && (c_sub == 4'd2);
// P2i Lab (the Fast core, 2026-12-16): four short paths at the Fast setting (t_rate 0), for what Quake's pictures wait
// for in this FPU (cycles from one command to the next, the next one waiting):
//   fildx: FILD m16 / m32 whose operand comes with the command is converted in S_FCVT (fild_q) and written there, as an
//          FLD m32: 5 -> 1. It is exact and raises nothing but the stack fault, checked there as before.
//   fistx: FIST / FISTP m16 / m32 rounded in S_RD0W (fist_q), as R29's FST m32: the image goes out from there, 4 cycles
//          sooner. Not a NaN, an infinity, a denormal, a magnitude near the format's end (which could overflow in the
//          rounding) nor PE unmasked: fpu_arith then, as before (started a cycle later: a_start).
//   regmv: FLD ST(i) (its source valid, ST(7) empty) and FST / FSTP ST(i) (ST(0) valid) move the register in S_RD0W, a
//          last state for R19: 3 -> 1 and 2 -> 1. The stack is checked at the command (rmv_ld, rmv_st), as umx5 does.
//   fcomx: a compare of two plain numbers (p3c: a true zero, or a normal number of exponent field 3000h-4FFFh) with an m32 /
//          m64 operand or ST(i) is done in its operand state (S_FCVT, S_RD0W): the FPU is idle 2 cycles sooner, and FNSTSW
//          waits for that. Others: fpu_arith, as before (started a cycle later).
// +p2i_fildx_off, +p2i_fistx_off, +p2i_regmv_off, +p2i_fcomx_off (simulation): as before. Broken versions for the checks:
// +p2i_fildx_break (a negative integer's magnitude left in one's complement), +p2i_fistx_break=1 (the bits shifted out of
// the high half not looked at) / 2 (a rounding that overflows not left to fpu_arith) / 3 (C1 left 0), +p2i_regmv_break=1
// (a command taken in S_RD0W sees the stack before it) / 2 (the stack not checked), +p2i_fcomx_break (negative numbers
// compared as positive ones).
`ifdef P2I_CORE_FAST
reg       fildx_off_sim = 1'b0, fistx_off_sim = 1'b0, regmv_off_sim = 1'b0, fcomx_off_sim = 1'b0;
reg       fildx_break_sim = 1'b0, fcomx_break_sim = 1'b0;
reg [1:0] fistx_break_sim = 2'd0, regmv_break_sim = 2'd0;
// synthesis translate_off
integer fistx_bv, regmv_bv;
initial begin
    if ($test$plusargs("p2i_fildx_off")) fildx_off_sim = 1'b1;
    if ($test$plusargs("p2i_fistx_off")) fistx_off_sim = 1'b1;
    if ($test$plusargs("p2i_regmv_off")) regmv_off_sim = 1'b1;
    if ($test$plusargs("p2i_fcomx_off")) fcomx_off_sim = 1'b1;
    if ($test$plusargs("p2i_fildx_break")) fildx_break_sim = 1'b1;
    if ($test$plusargs("p2i_fcomx_break")) fcomx_break_sim = 1'b1;
    if ($value$plusargs("p2i_fistx_break=%d", fistx_bv)) fistx_break_sim = fistx_bv[1:0];
    if ($value$plusargs("p2i_regmv_break=%d", regmv_bv)) regmv_break_sim = regmv_bv[1:0];
end
// synthesis translate_on
wire       fildx_on = !fildx_off_sim && (t_rate == 17'd0);
wire       fistx_on = !fistx_off_sim && (t_rate == 17'd0);
wire       regmv_on = !regmv_off_sim && (t_rate == 17'd0);
wire       fcomx_on = !fcomx_off_sim && (t_rate == 17'd0);
`else
wire       fildx_on = 1'b0;
wire       fistx_on = 1'b0;
wire       regmv_on = 1'b0;
wire       fcomx_on = 1'b0;
wire [1:0] regmv_break_sim = 2'd0;
`endif
wire       c_fildx = fildx_on && (c_cls == CLS_LOAD) && ((c_mfmt == MF_I16) || (c_mfmt == MF_I32));
wire       c_opnd = cmd_ld && ((c_go == S_LDIN) || c_ldcw);
wire [4:0] c_go_ld = c_ldcw ? S_FIN :
                     ((c_mfmt == MF_F32) || (c_mfmt == MF_F64) || (c_mfmt == MF_F80) || c_fildx) ? S_FCVT : S_CVT;

reg [4:0]  state;
// P2i Lab (fptr, 2026-12-23): x87_control always asks for 32-bit units and a protected mode's image; check "P2I FPTR"
wire       i_o32 = 1'b1, i_pm = 1'b1;
// synthesis translate_off
always @(posedge clk) if (rst_n && cmd_valid && !(cmd_o32 && cmd_pm)) $fatal(1, "P2I FPTR MISMATCH: a command of 16-bit units or real mode");
// synthesis translate_on
reg        i_spec;                  // the store waits for spec_go before its write-back
reg  [1:0] wdgo_break_sim = 2'd0;   // P2i Lab (wdgo): +p2i_wdgo_break=1 (simulation), a broken version for the check: a
                                    // stack fault writes fpu_arith's result; 2, a store sends ST(0) instead of its image
// synthesis translate_off
initial if (!$value$plusargs("p2i_wdgo_break=%d", wdgo_break_sim)) wdgo_break_sim = 2'd0;
// synthesis translate_on
reg        wbhold_break_sim = 1'b0; // P2i Lab (wbhold): +p2i_wbhold_break (simulation), a broken version for the check: every class waits
// synthesis translate_off
initial if ($test$plusargs("p2i_wbhold_break")) wbhold_break_sim = 1'b1;
// synthesis translate_on
reg        p3s_r;                   // P2i Lab (umx5): FLD ST(i) / FXCH found safe at its command
reg [3:0]  d_cls, d_sub;
reg [2:0]  d_mfmt = 3'd0;
reg        d_dest_sti, d_rev;
reg [1:0]  d_pops;
wire       i_mem = (i_fop[7:6] != 2'b11);
wire [2:0] i_sti = i_fop[2:0];
wire [2:0] p_sti = top + i_sti;      // physical register of ST(i)
// R19 (z486, P2i Lab): a command can be taken in the last state of the instruction before (acc_ok,
// below the 486 durations): top_c, empty_c are the stack it sees, after that state's pops and
// pushes. Simulation switches: +p2i_r19_off (commands taken in S_IDLE only, as before),
// +p2i_r19_break=N (broken versions for the checks: 1 no forwarding of the register written in
// the cycle of the take, 2 the renaming FXCH sees the stack before that cycle's pops and pushes,
// 3 the write of that cycle lands with the map after the renaming, 4 ST(0) read at the top before
// that cycle's pops and pushes)
reg       r19_off_sim = 1'b0;
reg [2:0] r19_break_sim = 3'd0;
// synthesis translate_off
integer r19_bv;
initial begin
    if ($test$plusargs("p2i_r19_off")) r19_off_sim = 1'b1;
    if ($value$plusargs("p2i_r19_break=%d", r19_bv)) r19_break_sim = r19_bv[2:0];
end
// synthesis translate_on
// R21 (z486, P2i Lab): a load converted by fpu_arith (FILD, FBLD, FLD m32 / m64 of a denormal) is
// written back in S_CVTW at fpu_arith's done (S_WB's work there, no S_RD0W / S_WB), a last state
// for R19; an exact FST / FSTP m32 / m64 (its image from ST(0)) goes from S_RD0W to S_STOUT (no
// S_OPW) when its destination is checked. Simulation switches: +p2i_r21_off (as before),
// +p2i_r21_break=N (broken versions for the checks: 1 a command taken in S_CVTW sees the stack
// before the push, 2 the write-back of S_CVTW without FBLD's -0, 3 the exact store goes on
// before its destination is checked, 4 the write-back of S_CVTW ignores an unmasked IE / DE)
reg       r21_off_sim = 1'b0;
reg [2:0] r21_break_sim = 3'd0;
reg       fldde_off_sim = 1'b0;      // (fldde)
// synthesis translate_off
initial if ($test$plusargs("p2i_fldde_off")) fldde_off_sim = 1'b1;
integer r21_bv;
initial begin
    if ($test$plusargs("p2i_r21_off")) r21_off_sim = 1'b1;
    if ($value$plusargs("p2i_r21_break=%d", r21_bv)) r21_break_sim = r21_bv[2:0];
end
// synthesis translate_on
wire       acc_ok;                   // R19: a command may be taken in this last state
wire       p3_safe_as;               // P2i Lab (p3e): p3_safe without p3_safe_e, for acc_pre (see p3e below)
wire       acc_take;                 // ...and one is
wire [2:0] top_c;                    // the top a command taken in this cycle sees
wire [7:0] empty_c;                  // ...and the empty bits
// R10: a command FXCH ST(i) renamed in its command cycle: both registers valid (else the stack
// fault of S_WB), no 486 duration (the 486 settings keep the timed path)
wire [2:0] c_top = (r19_break_sim == 3'd2) ? top : top_c;
wire [7:0] c_emp = (r19_break_sim == 3'd2) ? empty : empty_c;
wire [2:0] c_px  = c_top + cmd_fop[2:0];
wire       c_xren;                                              // P2i Lab (xchtwo): with top_c, below
// P2i Lab (umx5, the Fast core, 2026-12-11): an FLD ST(i) whose ST(i) is valid and whose ST(7) is
// empty, or an FXCH renamed at its command (c_xren: both registers valid), can raise no exception:
// these two raise only the stack faults (no IE for a signaling NaN in a register, no DE, no PE), and
// the stack they see is checked here, at their command (c_top, c_emp: R19's stack after this cycle).
// p3s_r holds it for the instruction; fpu_core's p3_safe (below) then lets the next x87 instruction
// go before it ends, as for an arithmetic one. +p2i_umx5_off (simulation): not used;
// +p2i_umx5_break (simulation, a broken version for the checks): the stack is not looked at.
// P2i Lab (umx9, the Fast core, 2026-12-14): also an FST / FSTP ST(i) whose ST(0) is valid (FSTP1, D9
// D8+i, has no underflow check: always), and FLDZ, FLD1 and the other constants whose ST(7) is empty:
// these raise only the stack faults too (FST ST(i) copies the register as it is: no IE for a
// signaling NaN, no PE; a constant raises no PE). WinPlay3's M/S stereo loop (FST ST(3), FSTP ST(1))
// and its synthesis (FLDZ) waited for them under 0x133A. +p2i_umx9_off (simulation): as before;
// +p2i_umx9_break (simulation, a broken version for the checks): the stack is not looked at for them.
// P2i Lab (umx10, the Fast core, 2026-12-14): and an FLD m32 / m64 from x87_control's direct queue
// whose operand is a normal number or a zero (cmd_u10, umx6's test) and whose ST(7) is empty: no IE
// (no signaling NaN, no stack overflow), no DE (no denormal), never PE. The next command is then
// taken in its S_FCVT (acc_pre). WinPlay3's M/S loop: each FST ST(3) waited for the FLD m32 before
// it. +p2i_umx10_off (simulation): as before; +p2i_umx10_break (a broken version for the checks):
// the stack is not looked at (and x87_control does not look at the operand).
reg        umx5_off_sim = 1'b0;
reg        umx5_break_sim = 1'b0;
reg        umx9_off_sim = 1'b0;
reg        umx9_break_sim = 1'b0;
reg        umx10_off_sim = 1'b0;
reg        umx10_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx5_off")) umx5_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx5_break")) umx5_break_sim = 1'b1;
    if ($test$plusargs("p2i_umx9_off")) umx9_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx9_break")) umx9_break_sim = 1'b1;
    if ($test$plusargs("p2i_umx10_off")) umx10_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx10_break")) umx10_break_sim = 1'b1;
end
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire       c_fstp1 = (cmd_fop[10:3] == 8'b001_11_011);
wire       p3s_u9  = !umx9_off_sim &&
                     (((c_cls == CLS_STORE) && !c_mem && (!c_emp[c_top] || c_fstp1 || umx9_break_sim)) ||
                      ((c_cls == CLS_CONST) && (c_emp[c_top - 3'd1] || umx9_break_sim)));
wire       p3s_u10 = !umx10_off_sim && (c_cls == CLS_LOAD) && c_mem && cmd_u10 &&
                     (c_emp[c_top - 3'd1] || umx10_break_sim);
`else
wire       p3s_u9  = 1'b0;
wire       p3s_u10 = 1'b0;
`endif
wire       p3s_n, c_rmv_ld, c_rmv_st;                            // P2i Lab (umxtwo): with top_c, below; here the former terms,
wire       p3s_old = !umx5_off_sim &&                            //   the reference of its check
                    (((c_cls == CLS_LOAD) && !c_mem &&
                      ((!c_emp[c_px] && c_emp[c_top - 3'd1]) || umx5_break_sim)) ||
                     ((c_cls == CLS_XCH) && (c_xren || umx5_break_sim)) ||
                     p3s_u9 || p3s_u10);
// P2i Lab (regmv): the moves between registers done in S_RD0W, found at the command on the stack it sees
wire       c_rmv_ld_old = regmv_on && (c_cls == CLS_LOAD) && !c_mem &&
                      ((!c_emp[c_px] && c_emp[c_top - 3'd1]) || (regmv_break_sim == 2'd2));
wire       c_rmv_st_old = regmv_on && (c_cls == CLS_STORE) && !c_mem && (!c_emp[c_top] || (regmv_break_sim == 2'd2));
reg        rmv_ld, rmv_st;
wire [2:0] p_st1 = top + 3'd1;
wire [2:0] p_m1  = top - 3'd1;       // ST(7): the register a push writes
// D9 D8+i (FSTP1, undocumented): FSTP ST(i) without the stack underflow check; an empty
// ST(0) is only popped (a real x87)
wire       i_fstp1 = (i_fop[10:3] == 8'b001_11_011);
// P2i Lab (x87pre, timing only, 2026-12-17): FTST, a register form and a reversed operation, decoded with the command: registers
// beside its class. They chose fpu_arith's operands from the class and the operation code, in front of the longest circuits of
// the x87. Check "P2I X87PRE"; +p2i_x87pre_break=1, 2, 3 (simulation only, broken versions for it): FTST is not told; a memory form
// is taken for a register form; FTST's second operand does not count as zero.
(* preserve *) reg i_ftst_r = 1'b0;
(* preserve *) reg e_rr_r = 1'b0;
(* preserve *) reg e_rv_r = 1'b0;
// P2i Lab (stmem, timing only, 2026-12-23): "a store to memory" beside them: the class went through two gates and a far wire to spec_res, in front of the
// stall and of everything behind it. Check "P2I X87PRE" too; +p2i_x87pre_break=... : 4, a store to a register counts as well.
(* preserve *) reg e_stm_r = 1'b0;
reg  [2:0] x87pre_break_sim = 3'd0;
wire       i_ftst  = i_ftst_r;
// synthesis translate_off
initial if (!$value$plusargs("p2i_x87pre_break=%d", x87pre_break_sim)) x87pre_break_sim = 3'd0;
always @(posedge clk)
    if (rst_n && (state != S_IDLE) && (e_stm_r !== (i_mem && (d_cls == CLS_STORE))))
        $fatal(1, "P2I X87PRE MISMATCH: a store to memory %b, class %0d.%0d memory %b", e_stm_r, d_cls, d_sub, i_mem);
wire       p2i_x7p_ft = (d_cls == CLS_CMP) && (d_sub == 4'd2);
wire       p2i_x7p_ac = (d_cls == CLS_ARITH) || (d_cls == CLS_CMP);
always @(posedge clk)
    if (rst_n && (state != S_IDLE) && ({i_ftst_r, e_rr_r, e_rv_r} !== {p2i_x7p_ft, !i_mem && !p2i_x7p_ft && p2i_x7p_ac, d_rev && p2i_x7p_ac}))
        $fatal(1, "P2I X87PRE MISMATCH: FTST %b register form %b reversed %b, class %0d.%0d memory %b reversed %b", i_ftst_r, e_rr_r, e_rv_r,
               d_cls, d_sub, i_mem, d_rev);
// synthesis translate_on

// P2i Lab (fmtr, timing only, 2026-12-24): the format of the memory operand, decoded with the command like the registers above. d_mfmt's bits went
// through a gate with 70 readers in front of the operand's conversion, and so of the multiplier, the short compare, the short unit and the
// register file's write data. One register for each group of readers: _l and _h the low and the high half of the other operand's bus (f_ldm),
// _t the operand's tests (fcv_*), _s the short unit's operand (sp_bm); fi16_r an m16 integer (FILD), fden_r an m32 or m64, d_cmp_r a compare.
// Check "P2I FMTR", in every clock. +p2i_fmtr_break=N (simulation only, broken versions for it): 1, an m80 is told to the high half alone; 2, an
// m64 not to the short unit; 3, a compare is not told; 4, an m16 integer is an m32.
(* preserve, dont_merge *) reg f80l_r = 1'b0;
(* preserve, dont_merge *) reg f80h_r = 1'b0;
(* preserve, dont_merge *) reg f64l_r = 1'b0;
(* preserve, dont_merge *) reg f64h_r = 1'b0;
(* preserve, dont_merge *) reg f64t_r = 1'b0;
(* preserve, dont_merge *) reg f64s_r = 1'b0;
(* preserve *) reg fi16_r = 1'b0;
(* preserve *) reg fden_r = 1'b0;
(* preserve *) reg d_cmp_r = 1'b0;
reg  [2:0] fmtr_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_fmtr_break=%d", fmtr_break_sim)) fmtr_break_sim = 3'd0;
integer    p2i_fr_n = 0, p2i_fr_8 = 0, p2i_fr_6 = 0, p2i_fr_i = 0;
always @(posedge clk) if (rst_n) begin
    if (({ f80l_r, f80h_r, f64l_r, f64h_r, f64t_r, f64s_r, fi16_r, fden_r } !==
         { {2{d_mfmt == MF_F80}}, {4{d_mfmt == MF_F64}}, d_mfmt == MF_I16, (d_mfmt == MF_F32) || (d_mfmt == MF_F64) }) ||
        ((state != S_IDLE) && (d_cmp_r !== (d_cls == CLS_CMP))))
        $fatal(1, "P2I FMTR MISMATCH: m80 %b%b m64 %b%b%b%b m16 %b float %b compare %b: format %0d, class %0d", f80l_r, f80h_r, f64l_r, f64h_r, f64t_r,
               f64s_r, fi16_r, fden_r, d_cmp_r, d_mfmt, d_cls);
    if (state == S_FCVT) begin
        p2i_fr_n = p2i_fr_n + 1;
        if (f80l_r) p2i_fr_8 = p2i_fr_8 + 1;
        if (f64t_r) p2i_fr_6 = p2i_fr_6 + 1;
        if (fi16_r) p2i_fr_i = p2i_fr_i + 1;
    end
end
final $display("[fpu_core] fmtr coverage: %0d memory operands (m80 %0d, m64 %0d, m16 integers %0d)", p2i_fr_n, p2i_fr_8, p2i_fr_6, p2i_fr_i);
// synthesis translate_on

`ifdef P2I_CORE_FAST
(* preserve, dont_merge *) reg cmem_h_r = 1'b0;      // P2i Lab (cmpsrc, at the short compare): the instruction has a memory operand; for the high and the
(* preserve, dont_merge *) reg cmem_l_r = 1'b0;      //   low half of that compare's other operand
reg  [1:0] cmpsrc_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_cmpsrc_break=%d", cmpsrc_break_sim)) cmpsrc_break_sim = 2'd0;
// synthesis translate_on
`endif

wire       x_none = (x_left == 5'd0);           // (mcnt)
wire       x_more = (x_left[1:0] != 2'd0);       // in S_LDIN, S_STOUT
wire       x_last = !x_left[1];                  // in S_LDIN, S_STOUT: this one is the last (or none is left)
wire       unit4  = !x_tail || x_left[1];        // this one is a double word
// synthesis translate_off
reg  [6:0] p2i_byt, p2i_off;                     // P2I MCNT: the bytes of the operand, the bytes transferred so far
wire [6:0] p2i_ml = p2i_byt - p2i_off;
wire       p2i_u4 = (p2i_ml >= 7'd4);
wire [2:0] p2i_ub = p2i_u4 ? 3'd4 : 3'd2;
// synthesis translate_on

//------------------------------------------------------------------------------ working registers

// obuf: the memory operand. A load shifts the units in from the top (the operand ends
// top-aligned: an operand of n bytes in obuf[79:80-8n]); a store loads the value at
// the bottom and shifts the units out from the bottom.
reg [79:0] obuf;
reg [79:0] st0;                      // ST(0)
reg [79:0] opb;                      // second operand: ST(i), the converted memory operand,
                                     // 0 for FTST; the register sent or received by FSAVE / FRSTOR
reg        e0, ei;                   // ST(0), ST(i) empty
reg [5:0]  cvt_fl;                   // flags of the operand conversion (DE, IE)
reg        fault;                    // stack fault of the current instruction
reg        abort;                    // the instruction stops without result
reg        st_ex;                    // FST m32 / m64 of an exact value: its image is in obuf, no
                                     // fpu_arith (fst_x)
reg        st_c1;                    // P2i Lab (R29): ...or of a value rounded by fst_r32: its C1
reg        st_pe;                    // ...and its PE (both 0 for an exact value)
reg        st_skip_r;
reg [15:0] tw;                       // tag word computed for FSTENV / FSAVE
reg [3:0]  tcount;
// image streaming
reg [6:0]  e_k;                      // byte index in the image
reg [2:0]  e_n;                      // number of bytes waiting (store) or received (load), in obuf (ebuf, below)
// synthesis translate_off
// P2I XBUS (the data buses, below): obuf, opb, the image's bytes, the tag word and the write data as they were loaded before
reg [79:0] p2i_obuf, p2i_opb, p2i_wd;
reg [31:0] p2i_ebuf;
reg [15:0] p2i_tw;
// synthesis translate_on
reg [2:0]  e_r;                      // register ST(e_r) of the image
reg [3:0]  e_j;                      // its byte
reg        e_have, e_fetch;          // FSAVE: opb holds ST(e_r); its read is under way
// FBLD, FBSTP, FXTRACT
reg [5:0]  bcd_k;                    // FBLD: digit (17 down to 0); FBSTP: bits left to convert
reg        bcd_ph;                   // FBLD: x 10, then + digit; FBSTP: magnitude done
reg        bcd_neg;                  // sign of the decimal integer
reg        ovf_f;                    // FXTRACT: the stack fault is an overflow

//------------------------------------------------------------------------------ register file (inferred RAM)

reg  [7:0]  ram_ra;
reg  [79:0] ram_rd;
reg         ram_we;
reg         p2i_nzw_r = 1'b0, p2i_nzb_r = 1'b0;          // P2i Lab (npk, simulation only)
reg  [7:0]  ram_wa;
reg  [79:0] ram_wd;
wire [2:0]  p_er = top + e_r;        // FSAVE / FRSTOR: ST(e_r)
// R10: the RAM slot of an address (a stack register through rmap, the others as they are).
// FXCH ST(i) with both registers valid at Fast (no 486 duration) exchanges rmap[top] and
// rmap[top + i] in its command cycle instead of moving the two values through the RAM (S_RD0W,
// S_RDIW, S_WB, S_XCH2). A write that lands in that cycle (the instruction before) goes to the
// slot of the map before the exchange: the value moves with its register. The forwarding
// below compares register numbers, the same thing as slots (rmap is a permutation).
function [7:0] slot; input [7:0] a; input [23:0] m;
    slot = (a[7:3] == 5'd0) ? { 5'd0, m[{ a[2:0], 1'b0 } + { 2'd0, a[2:0] } +: 3] } : a;
endfunction
// R19: a write issued in the cycle in which a renaming FXCH is taken in the last state of the
// instruction before (xacc_d in the next cycle, when it lands) goes to the slot of the map before
// the exchange (rmap_d), as a write that lands in the command cycle of an FXCH taken in S_IDLE
// P2i Lab (rmapd, space only, 2026-12-23): the map before the exchange (rmap_d) is not kept: that FXCH exchanged the slots of ST(0) and of its
// ST(i), which are top and p_sti in the clock behind its take (S_FIN, its FOP in i_fop), so the slot that one of the two had is the
// other's now. The Fast core takes the slots, not the numbers: ST(0)'s old one, which port 1 read in the take's clock (wa_so), and its
// present one, ST(i)'s old one: a last gate behind the map, whose way to fwd_hit2 is a long one. Check "P2I RMAPD": the former slot, in every
// clock. +p2i_x87sp_break=N (simulation only): broken versions of the x87's space changes, N at the place of each; 32: ST(i)'s slot stays.
reg         xacc_d;
reg  [5:0]  sp_brk = 6'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_x87sp_break=%d", sp_brk)) sp_brk = 6'd0;
// synthesis translate_on
wire        wa_xc = xacc_d && (r19_break_sim != 3'd3);
wire        wa_x0 = wa_xc && (ram_wa[2:0] == top);
wire        wa_xi = wa_xc && (ram_wa[2:0] == p_sti) && (sp_brk != 6'd32);
wire        u_ix;                                                       // (ucadr, set below)
wire [7:0]  u_ia;
wire [7:0]  ram_ra_s = u_ix ? u_ia : slot(ram_ra, rmap);                // (ucadr)
// synthesis translate_off
initial if (!$value$plusargs("p2i_ucadr_break=%d", ucadr_break_sim)) ucadr_break_sim = 2'd0;
wire [7:0]  p2i_ua_n = (state == S_MCD) ? uw[34:27] + (uw[14] ? mj[7:0] : 8'd0) : uw[26:19] + (uw[13] ? mj[7:0] : 8'd0);
wire [2:0]  p2i_ua_s = top + p2i_ua_n[2:0];
wire [7:0]  p2i_ua_r = slot((p2i_ua_n < 8'd8) ? { 5'd0, p2i_ua_s } : p2i_ua_n, rmap);
integer     p2i_ua_c = 0, p2i_ua_x = 0, p2i_ua_lo = 255, p2i_ua_hi = 0;
always @(posedge clk) if (rst_n && ((state == S_MCD) || (state == S_MCA))) begin
    p2i_ua_c = p2i_ua_c + 1;
    if (ram_ra_s !== p2i_ua_r) $fatal(1, "P2I UCADR MISMATCH: word %h J %h top %0d: address %02x, before %02x", uw, mj, top, ram_ra_s, p2i_ua_r);
    if (u_ix) begin
        p2i_ua_x = p2i_ua_x + 1;
        if (u_ia < p2i_ua_lo) p2i_ua_lo = u_ia;
        if (u_ia > p2i_ua_hi) p2i_ua_hi = u_ia;
    end
end
final $display("[fpu_core] ucadr coverage: %0d register numbers of the micro-ROM, %0d with an index (from %0d to %0d)", p2i_ua_c, p2i_ua_x, p2i_ua_lo, p2i_ua_hi);
// synthesis translate_on
`ifdef P2I_CORE_FAST
reg  [2:0]  wa_so;
always @(posedge clk) wa_so <= ram_ra_s[2:0];
wire [7:0]  wa_st0   = slot({ 5'd0, top }, rmap);
wire [7:0]  wa_sm    = slot(ram_wa, rmap);
wire [7:0]  ram_wa_s = { wa_sm[7:3], wa_x0 ? wa_so : wa_xi ? wa_st0[2:0] : wa_sm[2:0] };
`else
wire [7:0]  ram_wa_s = slot({ ram_wa[7:3], wa_x0 ? p_sti : wa_xi ? top : ram_wa[2:0] }, rmap);
`endif
// synthesis translate_off
reg  [23:0] rmap_d;
integer     p2i_rd_n = 0;
always @(posedge clk) begin
    rmap_d <= rmap;
    if (rst_n && (r19_break_sim != 3'd2) && (^{ ram_wa, rmap, rmap_d, top, p_sti, xacc_d } !== 1'bx) && (ram_wa_s !== slot(ram_wa, wa_xc ? rmap_d : rmap)))
        $fatal(1, "P2I RMAPD MISMATCH: register %02x behind an exchange (%b) of %0d and %0d is written in slot %02x, before %02x", ram_wa, xacc_d, top,
               p_sti, ram_wa_s, slot(ram_wa, wa_xc ? rmap_d : rmap));
    if (rst_n && ram_we && (ram_wa[7:3] == 5'd0) && (wa_x0 || wa_xi) && (top != p_sti)) p2i_rd_n = p2i_rd_n + 1;
end
final $display("[fpu_core] rmapd coverage: %0d registers written behind the exchange that moved them", p2i_rd_n);
// synthesis translate_on
always @(posedge clk) begin
    if (ram_we) regs[ram_wa_s] <= ram_wd;
    ram_rd <= regs[ram_ra_s];
end
// Write-to-read forwarding (z486, P2i Lab): an instruction taken in the first idle cycle after
// the one before reads ST(0) in the cycle where the last register write of the one before lands
// (S_IDLE goes straight to the operand states, below: S_RD0W, and S_FCVT for a command that
// brings its operand, R15); the RAM's read-during-write is not defined
// (M10K), so a read of the register written in the same cycle takes the written value. ram_ra is
// the address of this very cycle, after the pops and pushes of the instruction before (top
// changes in its last state, never in S_IDLE). Only that read can meet a write: the cycle in
// which a write lands (S_MCF, S_MCE3, S_XCH2, S_XT3, S_EIN, S_FIN or S_IDLE) is followed by a
// state that uses its read only for a command taken in S_IDLE; elsewhere this changes nothing.
// (R19: by slot, the same thing as by register number, except in the cycle after a renaming FXCH
// taken in the last state of the instruction before, where the landing write has the map before
// the exchange and the read the map after it.)
// R19: the read of the cycle in which a command is taken in the last state of the instruction
// before (ST(0) at top_c) misses the register written in that cycle, whose write lands in the next
// one: fwd2 takes it from ram_wd there.
reg         fwd_hit;                 // the last read met a write to its register
reg  [79:0] fwd_d;
reg         acc_d;                   // R19: a command was taken in the last state before
reg  [7:0]  ra_sd;                   // ...and its read slot
reg  [7:0]  ra_nd;                   // P2i Lab (xfwd): ...and the register's number
always @(posedge clk) begin
    fwd_hit <= ram_we && (ram_wa_s == ram_ra_s);
    fwd_d   <= ram_wd;
end
always @(posedge clk) begin
    if (!rst_n) begin
        acc_d  <= 1'b0;
        xacc_d <= 1'b0;
    end else begin
        acc_d  <= acc_take;
        xacc_d <= acc_take && c_xren;
    end
    ra_sd  <= ram_ra_s;
    ra_nd  <= ram_ra;
end
// P2i Lab (xfwd, timing only, 2026-12-17): fwd2 compared the two SLOTS: the written register's number went through the map (or
// the map before an exchange) first, on every operand's way into the arithmetic unit. In the clock behind a take (acc_d) the
// write's map is always the one that the read had: the same map, or rmap_d behind a take that exchanges; a map is a permutation,
// so the two registers' numbers, both from registers, say the same. Check "P2I XFWD" (simulation, below): the compare of the
// slots. +p2i_xfwd_break=1 / 2 (simulation only, broken versions for it): the number's low bits only / a compare without acc_d.
// P2i Lab (xfwe, timing only, 2026-12-22): the compares themselves a clock earlier, in the clock of the take: they stood in front of the
// operands' whole way into the arithmetic unit. There the register that the last state writes is one of three (lw_dst: a push's new
// top, an arithmetic instruction's destination, ST(i) of a store), and the reads are those of top_n and top_n + i (in a take acc_pre
// holds, so top_c is top_n): all of it from registers. What is left here: was there a take, does it write.
// +p2i_xfwd_break=3: the top before the last state's pops and pushes.
reg        eqa_r, eqb_r;             // the write goes to the register read by port 1 / port 2 (lw_dst, below)
reg  [1:0] xfwd_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_xfwd_break=%d", xfwd_break_sim)) xfwd_break_sim = 2'd0;
// synthesis translate_on
(* keep *) wire fwd2 = (acc_d || (xfwd_break_sim == 2'd2)) && ram_we && eqa_r && (r19_break_sim != 3'd1);
// synthesis translate_off
wire        fwd2_ref = acc_d && ram_we && (ram_wa_s == ra_sd) && (r19_break_sim != 3'd1);
integer     xfwd_n = 0, xfwd_x = 0;
always @(posedge clk) if (rst_n) begin
    if ((r19_break_sim != 3'd3) && (fwd2 !== fwd2_ref)) begin
        $display("P2I XFWD MISMATCH: forwarded %b, by the slots %b (written register %02x slot %02x, read %02x slot %02x, take %b exchange %b)",
                 fwd2, fwd2_ref, ram_wa, ram_wa_s, ra_nd, ra_sd, acc_d, xacc_d);
        $fatal(1, "P2I XFWD MISMATCH");
    end
    if (fwd2) xfwd_n = xfwd_n + 1;
    if (fwd2 && xacc_d) xfwd_x = xfwd_x + 1;
end
final $display("[fpu_core] xfwd coverage: registers forwarded %0d, behind an exchange %0d", xfwd_n, xfwd_x);
// synthesis translate_on
wire [79:0] ram_q = fwd2 ? ram_wd : fwd_hit ? fwd_d : ram_rd;   // the register read (every use of ram_rd)
// M1 (timing, P2i Lab): the read without fwd2 for the 486 durations that depend on an operand (notes
// 1, 2, 7, FPREM: is_zero, pi4_bits, prem_half into t_dur). fwd2 only meets the first state of a
// command taken in the last state of the instruction before (acc_pre: t_rate 0 and no 486 duration,
// so t_on is 0 for that instruction and nothing reads its t_dur: t_done, t_free, late, t_idle and
// the overshoots are all gated by t_on). Keeps the write slot's compare (ram_wa through the map)
// off t_dur. +p2i_m1_break: ram_rd alone there (no forwarding at all: a broken version).
reg m1_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_m1_break")) m1_break_sim = 1'b1;
// synthesis translate_on
wire [79:0] ram_qt = (fwd_hit && !m1_break_sim) ? fwd_d : ram_rd;
// R26 (P2i Lab, rd2): a second read port for ST(i), Fast core only. regs2 is a copy of the stack
// slots 0-7 (every write of one of them goes to both; two M10K, 80 bits wide). Its address, in the
// cycle in which a command is taken (S_IDLE, or the last state of the instruction before: R19), is
// the slot of ST(i) of that command, c_px = c_top + i through the map (c_top: the top after that
// state's pops and pushes, as the read of ST(0) at top_c). In S_RD0W, ram_q2 is ST(i) with the same
// two forwards as ram_q: fwd2b for the write issued in the take cycle (it lands in S_RD0W: R19's
// fwd2), fwd_hit2 for the write that lands in the take cycle. Simulation switches: +p2i_rd2_off,
// ST(i) read in S_RDIW as before; +p2i_rd2_break=N, a broken version for the checks: 1 no fwd2b,
// 2 no fwd_hit2, 3 the address from top (the stack before the last state's pops and pushes)
`ifdef P2I_CORE_FAST
reg       rd2_off_sim = 1'b0;
reg [1:0] rd2_break_sim = 2'd0;
// synthesis translate_off
integer rd2_bv;
initial begin
    if ($test$plusargs("p2i_rd2_off")) rd2_off_sim = 1'b1;
    if ($value$plusargs("p2i_rd2_break=%d", rd2_bv)) rd2_break_sim = rd2_bv[1:0];
end
// synthesis translate_on
(* ramstyle = "M10K" *) reg [79:0] regs2 [0:7];
reg  [79:0] ram_rd2;
wire [2:0]  rb_p     = (rd2_break_sim == 2'd3) ? (top + cmd_fop[2:0]) : c_px;
wire [7:0]  ram_rb_s = slot({ 5'd0, rb_p }, rmap);
always @(posedge clk) begin
    if (ram_we && (ram_wa_s[7:3] == 5'd0)) regs2[ram_wa_s[2:0]] <= ram_wd;
    ram_rd2 <= regs2[ram_rb_s[2:0]];
end
reg         fwd_hit2;               // the last port-2 read met a write to its register
reg  [7:0]  rb_sd;                  // ...and its slot
reg  [2:0]  rb_nd;                  // P2i Lab (xfwd): ...and the register's number
always @(posedge clk) begin
    fwd_hit2 <= ram_we && (ram_wa_s == ram_rb_s) && (rd2_break_sim != 2'd2);
    rb_sd    <= ram_rb_s;
    rb_nd    <= rb_p;
end
(* keep *) wire fwd2b = (acc_d || (xfwd_break_sim == 2'd2)) && ram_we && eqb_r && (rd2_break_sim != 2'd1);              // (xfwd, xfwe)
// synthesis translate_off
wire        fwd2b_ref = acc_d && ram_we && (ram_wa_s == rb_sd) && (rd2_break_sim != 2'd1);
always @(posedge clk)
    if (rst_n && (r19_break_sim != 3'd3) && (fwd2b !== fwd2b_ref)) begin
        $display("P2I XFWD MISMATCH: port 2 forwarded %b, by the slots %b (written register %02x slot %02x, read %0d slot %02x, take %b exchange %b)",
                 fwd2b, fwd2b_ref, ram_wa, ram_wa_s, rb_nd, rb_sd, acc_d, xacc_d);
        $fatal(1, "P2I XFWD MISMATCH");
    end
// synthesis translate_on
wire [79:0] ram_q2 = fwd2b ? ram_wd : fwd_hit2 ? fwd_d : ram_rd2;
`endif

//------------------------------------------------------------------------------ arithmetic unit

reg         a_start;
reg  [4:0]  a_op;
reg         a_cvt;                   // a = the memory operand (conversion), b = 0
reg         a_zx;                    // with a_cvt: a = the FXTRACT exponent
reg         a_rev;                   // a = opb, b = ST(0) (else a = ST(0), b = opb)
reg  [1:0]  a_pc;
reg         a_keep;
reg         a_dein;
wire        a_busy, a_done_r;
wire [79:0] a_z_r;                   // held until the next start
wire        a_ie_r, a_ze_r, a_oe_r, a_ue_r, a_pe_r, a_de_r, a_c1_r;
// R20 (P2i Lab): fpu_arith's early result (a rounded result in range, in S_RND2 itself): done, z
// and the flags one cycle sooner; the done that follows it is skipped (fpu_arith holds the same
// z and flags from then on)
wire        a_early;
wire [79:0] a_zn;
wire [6:0]  a_fln;
wire        a_p3ok;                  // P2i Lab (umx3): no exception but PE can come (p3_safe below)
wire        a_p3ok_now;              // P2i Lab (umx12): ...the value it takes at the end of a start cycle
reg         a_early_d;
always @(posedge clk) a_early_d <= rst_n && a_early;
// P2i Lab (sp24, the Fast core): the result of fpu_sp24 (fpu_arith.v), which takes the arithmetic on 24-bit numbers at
// 24-bit precision (sp_go, below): its done, in S_OPW, and no flag but PE
wire        sp_dn;
wire [39:0] sp_z;                    // sign, exponent, the significand's 24 high bits (to ram_wd: WD_AZ)
wire        sp_pe, sp_c1;
wire        sp_ab;                   // it has the operation started in the cycle before: fpu_arith drops it
wire        a_done = sp_dn || a_early || (a_done_r && !a_early_d);
wire [79:0] a_z = a_early ? a_zn : a_z_r;
wire        a_ie = !sp_dn && (a_early ? a_fln[6] : a_ie_r);
wire        a_ze = !sp_dn && (a_early ? a_fln[5] : a_ze_r);
wire        a_oe = !sp_dn && (a_early ? a_fln[4] : a_oe_r);
wire        a_ue = !sp_dn && (a_early ? a_fln[3] : a_ue_r);
wire        a_pe = sp_dn ? sp_pe : a_early ? a_fln[2] : a_pe_r;
wire        a_de = !sp_dn && (a_early ? a_fln[1] : a_de_r);
wire        a_c1 = sp_dn ? sp_c1 : a_early ? a_fln[0] : a_c1_r;
wire        fcx_go;                  // P2i Lab (fcomx): a compare done in its operand state (S_FCVT, S_RD0W)
wire [3:0]  fcx_cc;                  // ...its condition codes
wire [4:0]  a_q;                     // FPREM: { quotient valid, C2, Q2, Q1, Q0 }
wire [15:0] a_zexp;                  // FXTRACT: the exponent
// R14-lite (P2i Lab): fpu_arith started in the operand state itself (e_start, set below)
wire        e_start;
wire [4:0]  e_op;
wire [1:0]  e_pc;
wire        e_keep, e_dein, e_rev;
// M3 (area, P2i Lab): fpu_arith's operands: ST(0)'s side and the other side, for both starts (set
// below), exchanged by x_rev (opsel3: in their selects)
wire [79:0] a_in, b_in;
wire        x_rev;

// microcode (see fpu_micro.py for the micro-instruction format)
reg  [9:0]  upc;                     // micro-program counter
reg  [39:0] uw;                      // the micro-instruction at upc (registered ROM)
reg  [15:0] mj;                      // J: table index, exponent
reg  [2:0]  mq;                      // Q: quotient bits of TRED
reg  [3:0]  mcmp;                    // last compare: { unordered, greater, equal, less }
reg  [2:0]  mexc;                    // ZE DE IE raised by the program
reg  [2:0]  mrf;                     // PE UE OE of the final roundings
reg         mc1;                     // C1 of the last final rounding
reg         mnegf;                   // the result will be negated: RC mirrored
reg         mc2s;                    // C2 = 1 at the end
reg         m_rc1, m_fin;            // the running operation: RC, final (CW masks for OE, UE)
reg         a_jx;                    // with a_cvt: a = J (FROMJ)
`include "fpu_ucode.vh"
wire [4:0]  u_op  = uw[39:35];
wire [3:0]  u_d   = uw[18:15];
wire [9:0]  u_imm = uw[9:0];
// RAM addresses: 0-7 are ST(0)..ST(7)
// P2i Lab (ucadr, timing only, 2026-12-24): a number with J's index (uw[14] for A, uw[13] for B) is always one of the constants' tables, which stand at
// 96 and above: its sum goes straight to the register file's address (u_ix, ram_ra_s below), behind neither the test "a stack register?" nor
// the map of the slots, and one adder makes it for both states. Without an index that test is five bits of the micro-ROM's word. Check
// "P2I UCADR", in every clock of the two states: the former address. +p2i_ucadr_break=N (simulation only, broken versions for it): 1, B's index is not
// added; 2, a number of 8 to 15 (a temporary) counts as a stack register.
reg  [1:0]  ucadr_break_sim = 2'd0;
wire [2:0]  u_sa  = top + uw[29:27];
wire [2:0]  u_sb  = top + uw[21:19];
wire [7:0]  u_pa  = ((uw[34:31] == 4'd0) && (!uw[30] || (ucadr_break_sim == 2'd2))) ? { 5'd0, u_sa } : uw[34:27];
wire [7:0]  u_pb  = (uw[26:22] == 5'd0) ? { 5'd0, u_sb } : uw[26:19];
assign      u_ix  = ((state == S_MCD) && uw[14]) || ((state == S_MCA) && uw[13] && (ucadr_break_sim != 2'd1));
assign      u_ia  = ((state == S_MCD) ? uw[34:27] : uw[26:19]) + mj[7:0];
localparam [4:0] U_TRED = 5'd20, U_MOV = 5'd21, U_JMP = 5'd22, U_BCL = 5'd23, U_BCMP = 5'd24,
                 U_BQ = 5'd25, U_SETJ = 5'd26, U_SETX = 5'd27, U_END = 5'd28, U_FROMJ = 5'd29;
wire        u_ctl  = (u_op == U_JMP) || (u_op == U_BCMP) || (u_op == U_BQ) || (u_op == U_SETJ) ||
                     (u_op == U_SETX);
wire        u_oneop = (u_op == U_BCL) || ((u_op == U_MOV) && (u_imm[2:0] != 3'd4));
// the rounding of a final operation: RC, with up and down exchanged when the result will be negated
wire [1:0]  m_rcx = (mnegf && (rcf == 2'd1)) ? 2'd2 : (mnegf && (rcf == 2'd2)) ? 2'd1 : rcf;
wire        mc_on = (state == S_MCX) || (state == S_MCW);
wire [1:0]  a_rc = mc_on ? (m_rc1 ? m_rcx : 2'd0) : rcf;
wire        a_om = (mc_on && !m_fin) ? 1'b1 : om;   // internal operations: OE, UE masked
wire        a_um = (mc_on && !m_fin) ? 1'b1 : um;

// synthesis translate_off
// BCL classes of a value: { negative, unsupported, SNaN, QNaN, infinity, normal, denormal, zero } (zshr: s0_cl, below; the reference of P2I ZSHR)
function [7:0] mclass; input [79:0] v;
    reg [14:0] e; reg [63:0] m;
    begin
        e = v[78:64]; m = v[63:0];
        mclass = 8'd0;
        mclass[7] = v[79];
        if (e == 15'h7FFF) begin
            if (!m[63])                 mclass[6] = 1'b1;
            else if (m[62:0] == 63'd0)  mclass[3] = 1'b1;
            else if (m[62])             mclass[4] = 1'b1;
            else                        mclass[5] = 1'b1;
        end else if ((e != 15'd0) && !m[63]) mclass[6] = 1'b1;
        else if (m == 64'd0)             mclass[0] = 1'b1;
        else if (e == 15'd0)             mclass[1] = 1'b1;
        else                             mclass[2] = 1'b1;
    end
endfunction
// synthesis translate_on

// memory operand for a conversion (top-aligned in obuf), integers sign-extended to 64 bits;
// FBLD: the binary integer in opb; FXTRACT: its exponent; FROMJ: J
// P2i Lab (cvtin, space only, 2026-12-23): integers alone. FXTRACT's exponent comes through J (mj: the instruction uses it for nothing else);
// FBLD's integer is opb, which stands at the other operand's place (x1) and goes in exchanged (x_rev), and so does the converted form of a
// denormal m32 / m64 (f_cv: fromd, fpu_arith.v). Checks "P2I X0SEL" (cvt_ref: the former input) and "P2I X87REF", below.
// +p2i_x87sp_break=16 (simulation only, a broken version): J keeps its old value.
wire [63:0] cvt_in = a_jx ? { {48{mj[15]}}, mj } :
                     (d_mfmt == MF_I16) ? { {48{obuf[79]}}, obuf[79:64] } :
                     (d_mfmt == MF_I32) ? { {32{obuf[79]}}, obuf[79:48] } : obuf[79:16];
// synthesis translate_off
wire [63:0] cvt_ref = a_zx ? { {48{a_zexp[15]}}, a_zexp } : a_jx ? { {48{mj[15]}}, mj } :
                      (d_mfmt == MF_BCD) ? p2i_opb[63:0] :
                      (d_mfmt == MF_F32) ? { 32'd0, p2i_obuf[79:48] } :
                      (d_mfmt == MF_I16) ? { {48{p2i_obuf[79]}}, p2i_obuf[79:64] } :
                      (d_mfmt == MF_I32) ? { {32{p2i_obuf[79]}}, p2i_obuf[79:48] } : p2i_obuf[79:16];
// synthesis translate_on
wire [1:0]  kz_a, kz_b;               // P2i Lab (ksel, set below): zero chunks of a_in's and b_in's significands
wire        mo_q, mo_r;               // P2i Lab (mulop, set below): a multiplication's operands: ram_q first, ram_q second
wire [63:0] mo_p, mo_l;               // ...port 1's word and the bus of the other operand
wire [2:0]  mo_zs, mo_zp, mo_zl;      // ...which of the three low chunks are zero: in st0, in port 1's word, on the bus
wire [63:0] cvt_x;                    // P2i Lab (cvtx, set below): a conversion's integer

fpu_arith u_arith (
    .clk(clk), .rst_n(rst_n), .start(a_start || e_start), .abort(sp_ab), .op(a_start ? a_op : e_op), .a(a_in),    // (x0sel)
    // P2i Lab (fromd, space only, 2026-12-23): fpu_arith converts a denormal m32 / m64 only: whether a signaling NaN is kept does not matter,
    // nor the memory's form. An operation started from the registers (a_start) rounds to 64 bits (the microcode's) or not by PC at all
    // (a_pc was 3 for every one), and has no denormal from memory. a_keep, a_pc, a_rev, a_dein stay for the checks alone.
    .b(b_in), .rc(a_rc), .pc(pcf | {2{a_start}}), .om(a_om), .um(a_um), .de_in(e_dein),
    // R22-R24 (P2i Lab): fpu_arith's shortcuts at Fast only (the 486 core's rate is never 0)
    .fast(t_rate == 17'd0), .kz_a(kz_a), .kz_b(kz_b), .cv(cvt_x),
`ifdef P2I_CORE_FAST
    .mo_q(mo_q), .mo_r(mo_r), .mo_s(st0[63:0]), .mo_p(mo_p), .mo_l(mo_l), .mo_zs(mo_zs), .mo_zp(mo_zp), .mo_zl(mo_zl),
`endif
    .busy(a_busy), .done(a_done_r), .z(a_z_r),
    .f_ie(a_ie_r), .f_ze(a_ze_r), .f_oe(a_oe_r), .f_ue(a_ue_r), .f_pe(a_pe_r), .f_de(a_de_r), .f_c1(a_c1_r),
    .f_q(a_q), .zexp(a_zexp), .early(a_early), .z_n(a_zn), .fl_n(a_fln), .p3ok(a_p3ok),
    .p3ok_now(a_p3ok_now)
);
wire [5:0] a_flags = { a_pe, a_ue, a_oe, a_ze, a_de, a_ie };

wire        ob_big = (opb[63:0] >= 64'd1000000000000000000);              // FBSTP: 10^18 and more
// P2i Lab (bcd3, space only, 2026-12-23): FBLD: opb x 10 + or - the digit as one sum of three, in the second of a digit's two clocks (the
// first waits: the digits and opb stand still); a negative digit in one's complement, its 1 in the low place that opb x 8 leaves free.
// FBSTP: the same sum gives 2 x opb, and fpu_arith the magnitude (fbmag: A_TOIU), which was 0 - opb here. Check "P2I XBUS".
// +p2i_x87sp_break=21 (a broken version): that 1 is lost.
wire [3:0]  bcd_d = obuf[bcd_k[4:0] * 4 +: 4];          // digit k of the loaded operand
wire        bcd_l = (state == S_BCDLD);
wire [63:0] bcd_sum = ({ opb[60:0], 2'b00, bcd_neg && (sp_brk != 6'd21) } & {64{bcd_l}}) + { opb[62:0], 1'b0 } +
                      { {60{bcd_l && bcd_neg}}, (bcd_d ^ {4{bcd_neg}}) & {4{bcd_l}} };
// synthesis translate_off
// before (P2I XBUS): one 64-bit adder. FBLD: opb x 10 = (opb << 3) + (opb << 1), then +- digit;
// FBSTP: 0 - opb (magnitude of a negative integer)
wire [3:0]  p2i_bd = p2i_obuf[bcd_k[4:0] * 4 +: 4];          // digit k of the loaded operand
wire [63:0] p2i_bx = (state == S_BCDST) ? 64'd0 : bcd_ph ? p2i_opb[63:0] : { p2i_opb[60:0], 3'd0 };
wire [63:0] p2i_by = (state == S_BCDST) ? ~p2i_opb[63:0] : bcd_ph ? (bcd_neg ? ~{ 60'd0, p2i_bd } : { 60'd0, p2i_bd })
                                                             : { p2i_opb[62:0], 1'b0 };
wire        p2i_bc = (state == S_BCDST) || (bcd_ph && bcd_neg);
wire [63:0] p2i_bsum = p2i_bx + p2i_by + { 63'd0, p2i_bc };
wire [71:0] p2i_adj  = dabble(p2i_obuf[71:0]);
wire [79:0] p2i_az   = p2i_xr_early ? p2i_xr_zn : p2i_xr_z;                      // the former unit's result (P2I X87REF, below)
// synthesis translate_on
// FBSTP: double dabble step, 3 added to every digit of 5 or more
function [71:0] dabble; input [71:0] v;
    integer i;
    begin
        for (i = 0; i < 18; i = i + 1)
            dabble[i * 4 +: 4] = (v[i * 4 +: 4] >= 4'd5) ? v[i * 4 +: 4] + 4'd3 : v[i * 4 +: 4];
    end
endfunction
wire [71:0] bcd_adj = dabble(obuf[71:0]);

//------------------------------------------------------------------------------ helpers

// classes of an 80-bit value
function is_zero;    input [79:0] v; is_zero = (v[78:64] == 15'd0) && (v[63:0] == 64'd0); endfunction
// P2i Lab (zshr, space only, 2026-12-23): is it zero, are its 48, 32 or 16 low bits, is it an infinity: every question about ST(0), about the value
// that the register file gives or takes, about an m32 / m64 operand had gates of its own over the whole value. They share the zero tests of its
// pieces now. zc: which of the significand's four groups of 16 bits are zero; kzc: how many of the three low ones, from the bottom.
//   s0_*: ST(0) as it is registered: s0_cl, the microcode's classes (the former mclass); fxam_c; its count and class for the multiplier (below)
//   rq_*: ST(0) as the register file gives it, for the stores' shortcuts and the tag word: its 32, 39, 40 low bits, a zero, an infinity
// The former functions are the reference of the check "P2I ZSHR", in every clock. +p2i_x87sp_break=35 (a broken version): bits 38:32 not looked at.
function [3:0] zc;  input [63:0] m; zc = { m[63:48] == 16'd0, m[47:32] == 16'd0, m[31:16] == 16'd0, m[15:0] == 16'd0 }; endfunction
function [1:0] kzc; input [2:0] z;  kzc = { z[1] && z[0], z[0] && (!z[1] || z[2]) }; endfunction
function p3n; input [79:0] v; p3n = ((v[78:76] == 3'd3) || (v[78:76] == 3'd4)) && v[63]; endfunction         // a normal number, exponent field 3000h-4FFFh
wire [2:0] s0_z   = { st0[47:32] == 16'd0, st0[31:16] == 16'd0, st0[15:0] == 16'd0 };
wire       s0_f0  = (st0[62:48] == 15'd0) && (&s0_z);                      // bits 62:0
wire       s0_e0  = (st0[78:64] == 15'd0);
wire       s0_e1  = &st0[78:64];
wire       s0_ze  = s0_f0 && !st0[63];                                     // the significand
wire [7:0] s0_cl  = { st0[79], !s0_e0 && !st0[63], s0_e1 && st0[63] && !s0_f0 && !st0[62], s0_e1 && st0[63] && !s0_f0 && st0[62],
                      s0_e1 && st0[63] && s0_f0, !s0_e0 && !s0_e1 && st0[63], s0_e0 && !s0_ze, s0_e0 && s0_ze };
wire       rq_l32 = (ram_q[10:0] == 11'd0) && (ram_q[31:11] == 21'd0);
wire       rq_l39 = rq_l32 && ((ram_q[38:32] == 7'd0) || (sp_brk == 6'd35));
wire       rq_l40 = rq_l39 && !ram_q[39];
wire       rq_e0  = (ram_q[78:64] == 15'd0);
wire       rq_e1  = &ram_q[78:64];
wire       rq_h0  = (ram_q[62:40] == 23'd0) && rq_l40;                     // bits 62:0
wire       rq_inf = rq_e1 && ram_q[63] && rq_h0;
wire       rq_zero;                                                        // (the Fast core: from p3c_ramq, its class, below)
// synthesis translate_off
function is_special; input [79:0] v;   // tag 10: denormal, pseudo-denormal, unnormal, NaN, infinity
    is_special = (v[78:64] == 15'h7FFF) || ((v[78:64] == 15'd0) && (v[63:0] != 64'd0)) || !v[63];
endfunction
function [1:0] tag_of; input [79:0] v; input e;
    tag_of = e ? 2'b11 : is_zero(v) ? 2'b01 : is_special(v) ? 2'b10 : 2'b00;
endfunction
// FXAM: { C3, C2, C0 }
function [2:0] fxam; input [79:0] v; input e;
    reg [14:0] x; reg [63:0] m;
    begin
        x = v[78:64]; m = v[63:0];
        if (e)                                fxam = 3'b101;           // empty
        else if (x == 15'd0 && m == 64'd0)    fxam = 3'b100;           // zero
        else if (x == 15'd0)                  fxam = 3'b110;           // denormal
        else if (!m[63])                      fxam = 3'b000;           // unsupported
        else if (x == 15'h7FFF)               fxam = (m[62:0] == 63'd0) ? 3'b011 : 3'b001;   // infinity / NaN
        else                                  fxam = 3'b010;           // normal
    end
endfunction
// synthesis translate_on
// constants, rounded with RC: rounded up in magnitude in RN for all but 1 and log2(10),
// in RU for all but 1
function [79:0] konst; input [2:0] k; input [1:0] rc;
    reg up;
    begin
        up = ((k >= 3'd2) && (k <= 3'd5) && (rc == 2'd0)) || ((k >= 3'd1) && (k <= 3'd5) && (rc == 2'd2));
        case (k)
        3'd0: konst = { 16'h3FFF, 64'h8000000000000000 };                              // 1
        3'd1: konst = { 16'h4000, up ? 64'hD49A784BCD1B8AFF : 64'hD49A784BCD1B8AFE };   // log2(10)
        3'd2: konst = { 16'h3FFF, up ? 64'hB8AA3B295C17F0BC : 64'hB8AA3B295C17F0BB };   // log2(e)
        3'd3: konst = { 16'h4000, up ? 64'hC90FDAA22168C235 : 64'hC90FDAA22168C234 };   // pi
        3'd4: konst = { 16'h3FFD, up ? 64'h9A209A84FBCFF799 : 64'h9A209A84FBCFF798 };   // log10(2)
        3'd5: konst = { 16'h3FFE, up ? 64'hB17217F7D1CF79AC : 64'hB17217F7D1CF79AB };   // ln(2)
        default: konst = 80'd0;                                                         // 0
        endcase
    end
endfunction
// indefinite of a store format (bottom-aligned)
function [79:0] indef_of; input [2:0] f;
    case (f)
    MF_F32:  indef_of = { 48'd0, 32'hFFC00000 };
    MF_F64:  indef_of = { 16'd0, 64'hFFF8000000000000 };
    MF_I16:  indef_of = { 64'd0, 16'h8000 };
    MF_I32:  indef_of = { 48'd0, 32'h80000000 };
    MF_I64:  indef_of = { 16'd0, 64'h8000000000000000 };
    default: indef_of = INDEF;                              // m80 and BCD: the 80-bit indefinite
    endcase
endfunction

// P2i Lab (fptr, space only, 2026-12-23): byte e_k of the environment of FSTENV / FSAVE: the control, status and tag words in the low
// halves of the first three double words. x87_control makes the high halves and the pointers itself: any value here.
// +p2i_x87sp_break=19 (a broken version for "P2I XBUS"): the tag word's bytes exchanged.
wire [15:0] env_w = e_k[3] ? tw : e_k[2] ? sw : cw;
wire [7:0]  env_b = (e_k[0] ^ (e_k[3] && (sp_brk == 6'd19))) ? env_w[15:8] : env_w[7:0];

wire [6:0] env_size = i_o32 ? 7'd28 : 7'd14;
// (mcnt) every byte of the image (108 or 28) is through: e_k counts up to that number and stops
wire       e_end    = d_sub[3] ? (e_k[6] && e_k[5] && e_k[3] && e_k[2]) : (e_k[4] && e_k[3] && e_k[2]);
// FXAM { C3, C2, C0 } of ST(0): empty 101, zero 100, denormal 110, unsupported 000, infinity 011, NaN 001, normal 010 (zshr)
wire [2:0] fxam_c = e0 ? 3'b101 : s0_e0 ? { 1'b1, !s0_ze, 1'b0 } : !st0[63] ? 3'b000 : s0_e1 ? { 1'b0, s0_f0, 1'b1 } : 3'b010;
// P2i Lab (xtcls, timing only, 2026-12-24): FXTRACT's write-back (S_OPW, S_WB) looks at the class of an ST(0) that was loaded two states before
// (S_RD0W, S_EXEC, then S_OPW): it takes it from a register, which follows ST(0) by one clock. The test of ST(0)'s 80 bits stood in front of the
// register file's write enable. FXAM, whose S_WB comes straight behind S_RD0W, keeps fxam_c. Check "P2I XTCLS": the former class.
// +p2i_xtcls_break=1 (simulation only, a broken version for it): the register misses the clock behind ST(0)'s load.
reg        xtcls_break_sim = 1'b0;
reg  [2:0] fxam_r;
always @(posedge clk) if (!xtcls_break_sim || (state != S_EXEC)) fxam_r <= fxam_c;
// synthesis translate_off
initial if ($test$plusargs("p2i_xtcls_break=1")) xtcls_break_sim = 1'b1;
integer    xtcls_n = 0, xtcls_z = 0;
always @(posedge clk) if (rst_n && ((state == S_OPW) || (state == S_WB)) && (d_cls == CLS_UNARY) && (d_sub == 4'd10)) begin
    xtcls_n = xtcls_n + 1;
    if (fxam_c != 3'b010) xtcls_z = xtcls_z + 1;
    if (fxam_r !== fxam_c) $fatal(1, "P2I XTCLS MISMATCH: FXTRACT of %h (empty %b): class %b, before %b", st0, e0, fxam_r, fxam_c);
end
final $display("[fpu_core] xtcls coverage: %0d clocks of FXTRACT's write-back, %0d with a special operand", xtcls_n, xtcls_z);
// synthesis translate_on
// synthesis translate_off
longint    p2i_zc_n = 0, p2i_zc_z = 0;
always @(posedge clk) if (rst_n) begin
    if ({ fxam_c, s0_cl } !== { fxam(st0, e0), mclass(st0) })
        $fatal(1, "P2I ZSHR MISMATCH: ST(0) %h (empty %b): FXAM %b class %b, before %b %b", st0, e0, fxam_c, s0_cl, fxam(st0, e0), mclass(st0));
    if ({ rq_l32, rq_l39, rq_l40, rq_zero, rq_inf } !== { ram_q[31:0] == 32'd0, ram_q[38:0] == 39'd0, ram_q[39:0] == 40'd0, is_zero(ram_q), ram_q[78:0] == { 15'h7FFF, 64'h8000000000000000 } })
        $fatal(1, "P2I ZSHR MISMATCH: %h from the register file: low bits %b %b %b zero %b infinity %b", ram_q, rq_l32, rq_l39, rq_l40, rq_zero, rq_inf);
    if (f_cv !== fcvt(obuf, d_mfmt == MF_F64, d_cls == CLS_LOAD))
        $fatal(1, "P2I ZSHR MISMATCH: %h converted to %h, before %h (format %0d)", obuf, f_cv, fcvt(obuf, d_mfmt == MF_F64, d_cls == CLS_LOAD), d_mfmt);
    p2i_zc_n <= p2i_zc_n + 1; if (rq_l32 && !rq_zero) p2i_zc_z <= p2i_zc_z + 1;
end
final if (p2i_zc_n != 0) $display("[fpu_core] zshr coverage: %0d clocks, %0d of them with a number of 32 bits from the register file", p2i_zc_n, p2i_zc_z);
// synthesis translate_on

// FLD m32 / m64, and the m32 / m64 operand of an arithmetic or compare instruction, without
// fpu_arith: zero, normal, infinity, NaN (FLD quiets a signaling NaN, with IE; an arithmetic
// operand keeps it, the operation raises IE). A denormal goes through fpu_arith
// (normalization, DE). Result: { denormal, IE, value }.
// (zshr: the pieces of the operand that are zero: fz_a, fz_b, fz_c an m64's low double word, fz_m the fraction's high bits; fcv_h0 to fcv_ni64 are
// the nodes that fcvcls, below, keeps, whole: the operand's class stays one gate behind them, and the conversion is two behind them as before)
wire        fcv_is64 = f64t_r;                                              // (fmtr)
wire        fz_a     = (obuf[20:16] == 5'd0);
wire        fz_b     = (obuf[36:21] == 16'd0);
wire        fz_c     = (obuf[47:37] == 11'd0);
wire        fz_d     = (obuf[52:48] == 5'd0);
wire        fz_m     = fz_d && (obuf[66:53] == 14'd0);
(* keep *) wire fcv_h0   = (obuf[78:48] == 31'd0);
(* keep *) wire fcv_l0   = (obuf[47:16] == 32'd0);
(* keep *) wire fcv_ni32 = (obuf[78:71] == 8'hFF);
(* keep *) wire fcv_ni64 = (obuf[78:68] == 11'h7FF);
wire        fcv_zero = fcv_h0 && (!fcv_is64 || fcv_l0);
wire        fcv_x0   = (obuf[78:71] == 8'd0) && (!fcv_is64 || (obuf[70:68] == 3'd0));                         // the exponent field is 0
wire        fcv_ni   = fcv_is64 ? fcv_ni64 : fcv_ni32;                                                        // ... all ones: an infinity or a NaN
// P2i Lab (fcvx, timing only, 2026-12-20): the exponent + 16383 - 1023 (or - 127) is the format's own exponent with copies of its
// high bit's complement put behind that bit; a zero's is 0 and an infinity's or a NaN's 7FFFh if those copies alone are 0 or 1.
// The fraction's bits of a zero are 0 as they come. So one bit waits for the tests (fcv_md), not the whole number.
wire        fcv_md   = (!obuf[78] && !fcv_zero) || fcv_ni;
wire        fcv_sq   = fcv_ni && !(fcv_is64 ? obuf[67] : obuf[70]) && !(fz_m && (fcv_is64 ? fcv_l0 : (obuf[69:67] == 3'd0))) && (d_cls == CLS_LOAD);     // FLD of a signaling NaN
wire [81:0] f_cv     = fcv_is64 ?                                                                             // (fromd: a denormal has no integer bit)
    { fcv_x0 && !fcv_zero, fcv_sq, obuf[79:78], {4{fcv_md}}, obuf[77:68], !fcv_x0, obuf[67] || fcv_sq, obuf[66:16], 11'd0 } :
    { fcv_x0 && !fcv_zero, fcv_sq, obuf[79:78], {7{fcv_md}}, obuf[77:71], !fcv_x0, obuf[70] || fcv_sq, obuf[69:48], 40'd0 };
// synthesis translate_off
// the former conversion, for the checks
function [81:0] fcvt; input [79:0] ob; input f64; input quiet;
    reg        zero, den, nan_inf, snan;
    reg        mid;
    reg [14:0] x;
    reg [63:0] mx;
    begin
        if (f64) begin
            zero    = (ob[78:16] == 63'd0);
            den     = (ob[78:68] == 11'd0) && !zero;
            nan_inf = (ob[78:68] == 11'h7FF);
            mid     = (!ob[78] && !zero) || nan_inf;
            x       = { ob[78], {4{mid}}, ob[77:68] };                                       // + 16383 - 1023
            mx      = { ob[78:68] != 11'd0, ob[67:16], 11'd0 };                               // (fromd: a denormal has no integer bit)
        end else begin
            zero    = (ob[78:48] == 31'd0);
            den     = (ob[78:71] == 8'd0) && !zero;
            nan_inf = (ob[78:71] == 8'hFF);
            mid     = (!ob[78] && !zero) || nan_inf;
            x       = { ob[78], {7{mid}}, ob[77:71] };                                       // + 16383 - 127
            mx      = { ob[78:71] != 8'd0, ob[70:48], 40'd0 };
        end
        snan = nan_inf && (mx[61:0] != 62'd0) && !mx[62];
        if (snan && quiet) mx[62] = 1'b1;
        fcvt = { den, snan && quiet, ob[79], x, mx };
    end
endfunction
wire [81:0] p2i_fcv = fcvt(p2i_obuf, d_mfmt == MF_F64, d_cls == CLS_LOAD);            // (P2I XBUS)
function [7:0] p2i_env; input [6:0] k;                                                // (P2I XBUS: the former env_byte, but the pointers)
    case (k)
    7'd0: p2i_env = cw[7:0];     7'd1: p2i_env = cw[15:8];
    7'd4: p2i_env = sw[7:0];     7'd5: p2i_env = sw[15:8];
    7'd8: p2i_env = p2i_tw[7:0]; 7'd9: p2i_env = p2i_tw[15:8];
    default: p2i_env = 8'hFF;
    endcase
endfunction
// synthesis translate_on
// synthesis translate_off
// P2I FCVX: the former conversion
wire        p2i_fx_64 = (d_mfmt == MF_F64);
wire        p2i_fx_z  = p2i_fx_64 ? (obuf[78:16] == 63'd0) : (obuf[78:48] == 31'd0);
wire        p2i_fx_n  = p2i_fx_64 ? (obuf[78:68] == 11'h7FF) : (obuf[78:71] == 8'hFF);
wire [14:0] p2i_fx_x  = p2i_fx_n ? 15'h7FFF : p2i_fx_z ? 15'd0 : p2i_fx_64 ? { 4'd0, obuf[78:68] } + 15'd15360 : { 7'd0, obuf[78:71] } + 15'd16256;
wire [63:0] p2i_fx_m0 = p2i_fx_z ? 64'd0 : p2i_fx_64 ? { 1'b1, obuf[67:16], 11'd0 } : { 1'b1, obuf[70:48], 40'd0 };
wire        p2i_fx_s  = p2i_fx_n && (p2i_fx_m0[61:0] != 62'd0) && !p2i_fx_m0[62] && (d_cls == CLS_LOAD);
wire [78:0] p2i_fx_r  = { p2i_fx_x, p2i_fx_m0[63] && !f_cv[81], p2i_fx_m0[62] || p2i_fx_s, p2i_fx_m0[61:0] };       // (fromd: f_cv[81])
always @(posedge clk)
    if (rst_n && (^obuf !== 1'bx) && (f_cv[78:0] !== p2i_fx_r))
        $fatal(1, "P2I FCVX MISMATCH: %h converted to %h, before %h (m64 %b)", obuf, f_cv[78:0], p2i_fx_r, p2i_fx_64);
// synthesis translate_on
`ifdef P2I_CORE_FAST
// synthesis translate_off
// P2i Lab (fildx): FILD m16 / m32 in S_FCVT: the magnitude normalized, exponent 3FFFh + 31 - its leading zeros; a zero is +0
// (fildt, below, has its place; this one is its reference)
function [79:0] fild_q; input [31:0] v; input brk;
    reg [31:0] a;
    reg        n4, n3, n2, n1, n0;
    begin
        a  = v[31] ? (~v + { 31'd0, !brk }) : v;
        n4 = (a[31:16] == 16'd0);
        if (n4) a = { a[15:0], 16'd0 };
        n3 = (a[31:24] == 8'd0);
        if (n3) a = { a[23:0], 8'd0 };
        n2 = (a[31:28] == 4'd0);
        if (n2) a = { a[27:0], 4'd0 };
        n1 = (a[31:30] == 2'd0);
        if (n1) a = { a[29:0], 2'd0 };
        n0 = !a[31];
        if (n0) a = { a[30:0], 1'b0 };
        fild_q = { v[31], a[31] ? (15'h401E - { 10'd0, n4, n3, n2, n1, n0 }) : 15'd0, a, 32'd0 };
    end
endfunction
wire [31:0] fi_v = (d_mfmt == MF_I16) ? { {16{obuf[79]}}, obuf[79:64] } : obuf[79:48];
// synthesis translate_on
wire        f_i  = (d_mfmt == MF_I16) || (d_mfmt == MF_I32);      // (in S_FCVT: fildx)
// P2i Lab (fildt, timing only, 2026-12-24): the integer stays at the top of its 32 bits, where obuf has it: an m16 with zeros below, through which
// the 1 of a negative number's magnitude is carried up. No multiplexer stands in front of the sum and of the normalization any more; an
// m16 is 16 places up already, so its exponent is 16 less (n4). Check "P2I FILDT": the former function, in every S_FCVT of a FILD.
// +p2i_fildt_break=N (simulation only, broken versions for it): 1, an m16's exponent is an m32's; 2, the bits below an m16 are not cleared.
reg  [1:0]  fildt_break_sim = 2'd0;
function [79:0] fild_t; input [31:0] o; input i16; input brk; input [1:0] brt;
    reg [31:0] a;
    reg        n4, n3, n2, n1, n0;
    begin
        a  = ({ o[31:16], o[15:0] & {16{!i16 || (brt == 2'd2)}} } ^ {32{o[31]}}) + { 31'd0, o[31] && !brk };
        n4 = (a[31:16] == 16'd0);
        if (n4) a = { a[15:0], 16'd0 };
        n3 = (a[31:24] == 8'd0);
        if (n3) a = { a[23:0], 8'd0 };
        n2 = (a[31:28] == 4'd0);
        if (n2) a = { a[27:0], 4'd0 };
        n1 = (a[31:30] == 2'd0);
        if (n1) a = { a[29:0], 2'd0 };
        n0 = !a[31];
        if (n0) a = { a[30:0], 1'b0 };
        fild_t = { o[31], a[31] ? (15'h401E - { 10'd0, n4 || (i16 && (brt != 2'd1)), n3, n2, n1, n0 }) : 15'd0, a, 32'd0 };
    end
endfunction
wire [79:0] fi_q = fild_t(obuf[79:48], fi16_r, fildx_break_sim, fildt_break_sim);
// synthesis translate_off
initial if (!$value$plusargs("p2i_fildt_break=%d", fildt_break_sim)) fildt_break_sim = 2'd0;
integer     fildt_n = 0, fildt_w = 0;
always @(posedge clk) if (rst_n && (state == S_FCVT) && f_i) begin
    fildt_n = fildt_n + 1;
    if (fi16_r) fildt_w = fildt_w + 1;
    if (!fildx_break_sim && (fi_q !== fild_q(fi_v, 1'b0)))
        $fatal(1, "P2I FILDT MISMATCH: the integer %h (m16 %b) is loaded as %h, before %h", obuf[79:48], fi16_r, fi_q, fild_q(fi_v, 1'b0));
end
final $display("[fpu_core] fildt coverage: %0d integers loaded in S_FCVT, %0d of them m16", fildt_n, fildt_w);
// synthesis translate_on
`else
wire        f_i  = 1'b0;
wire [79:0] fi_q = 80'd0;
`endif
// FLD m32 / m64 / m80: the value pushed (m80: the operand as it is)
wire [79:0] f_ld = (d_mfmt == MF_F80) ? obuf : f_i ? fi_q : f_cv[79:0];

// FST / FSTP m32 / m64 of a value that the format holds exactly, without fpu_arith (z486, P2i
// Lab): the memory image straight from ST(0), as FLD m32 / m64 does the other way. Exact: a
// zero, an infinity, or a normal value (integer bit set) with a normal exponent of the format
// (m32: 3F81h-407Eh, m64: 3C01h-43FEh) and no significand bit below its precision (m32: bits
// 39-0 zero, m64: bits 10-0 zero): fpu_arith stores these unrounded, with no flag and C1 = 0.
// The rest (denormal or zero results of nonzero values, rounding, overflow, NaNs, unsupported
// encodings) goes through fpu_arith. Result: { exact, image (bottom-aligned) }. The exponent
// field, e - 3F80h (m32) or e - 3C00h (m64), is { e[14], e[6:0] } or { e[14], e[9:0] } for
// those exponents, and these bits also give 0 for a zero and all ones for an infinity.
// (zshr: zi, a zero or an infinity; z40, z11: its low 40, 11 bits are zero)
function [64:0] fst_x; input [79:0] v; input f64; input zi; input z40; input z11;
    reg [14:0] e;
    reg [63:0] m;
    reg        n32, n64;
    begin
        e    = v[78:64];
        m    = v[63:0];
        // e in 3F81h-3FFFh or 4000h-407Eh; in 3C01h-3FFFh or 4000h-43FEh
        n32  = m[63] && z40 && (((e[14:7] == 8'h7F) && (e[6:0] != 7'h00)) ||
                                              ((e[14:7] == 8'h80) && (e[6:0] != 7'h7F)));
        n64  = m[63] && z11 && (((e[14:10] == 5'h0F) && (e[9:0] != 10'h000)) ||
                                              ((e[14:10] == 5'h10) && (e[9:0] != 10'h3FF)));
        fst_x = f64 ? { zi || n64, v[79], e[14], e[9:0], m[62:11] }
                    : { zi || n32, 32'd0, v[79], e[14], e[6:0], m[62:40] };
    end
endfunction
// ST(0) as the register file gives it in S_RD0W: exact for its store to m32 / m64
// (R29's simulation counters: after e_keep, below)
wire [64:0] st_x    = fst_x(ram_q, d_mfmt == MF_F64, rq_zero || rq_inf, rq_l40, ram_q[10:0] == 11'd0);
wire        st_x_ok = st_x[64] && ((d_mfmt == MF_F32) || (d_mfmt == MF_F64));
// P2i Lab (R29, fst32r, the Fast core, 2026-12-12): FST / FSTP m32 of a normal value (integer bit set) with an exponent of the
// format (3F81h-407Eh, as fst_x) that the format does not hold exactly: its image rounded here with RC, from ST(0) as the
// register file gives it in S_RD0W, and the store goes out from S_RD0W as R21's exact one (no fpu_arith: its S_OPW took 4
// cycles; WinPlay3's synthesis stores m32 results of products and sums, 14 % of its time in FSTP / FST m32). Rounding at bit
// 40: lsb m[40], guard m[39], sticky m[38:0]; the increment (RC: nearest even, down, up, chop) adds to the fraction m[62:40];
// when the fraction is all ones the increment would carry into the exponent: not here (fpu_arith, as before; at 407Eh that
// overflows). PE = guard or sticky, C1 = the increment (rounded up), as fpu_arith's TOF32 gives them (f_pe = r_rnz, f_c1 =
// r_c1r); no other flag can come (no NaN, no overflow, no underflow). With PE masked only (cw[5]): ES then stays as it was;
// FST m64 and the rest as before. Result: { ok, C1, PE, image }. +p2i_r29_off (simulation): as before; +p2i_r29_break=N
// (broken versions for the checks): 1 the increment dropped, 2 C1 left 0, 3 PE left out, 4 the all-ones fraction not excluded
function [34:0] fst_r32; input [79:0] v; input st; input [1:0] rc; input [2:0] brk;       // (zshr: st, the sticky bits m[38:0])
    reg [14:0] e;
    reg [63:0] m;
    reg        g, inc, n32, ones;
    begin
        e    = v[78:64];
        m    = v[63:0];
        g    = m[39];
        case (rc)
        2'd0:    inc = g && (st || m[40]);                  // nearest even
        2'd1:    inc = v[79] && (g || st);                  // down
        2'd2:    inc = !v[79] && (g || st);                 // up
        default: inc = 1'b0;                                // chop
        endcase
        if (brk == 3'd1) inc = 1'b0;
        n32  = m[63] && (((e[14:7] == 8'h7F) && (e[6:0] != 7'h00)) ||
                         ((e[14:7] == 8'h80) && (e[6:0] != 7'h7F)));
        ones = (m[62:40] == 23'h7FFFFF) && (brk != 3'd4);
        fst_r32 = { n32 && !(inc && ones), inc && (brk != 3'd2), (g || st) && (brk != 3'd3), 31'd0, inc };     // (sq: the image is made below)
    end
endfunction
reg       r29_off_sim = 1'b0;
reg [2:0] r29_break_sim = 3'd0;
// synthesis translate_off
integer r29_bv;
initial begin
    if ($test$plusargs("p2i_r29_off")) r29_off_sim = 1'b1;
    if ($value$plusargs("p2i_r29_break=%d", r29_bv)) r29_break_sim = r29_bv[2:0];
end
// synthesis translate_on
wire [34:0] st_r    = fst_r32(ram_q, !rq_l39, cw[11:10], r29_break_sim);
`ifdef P2I_CORE_FAST
// P2i Lab (fistx): FIST / FISTP m16 / m32 of ST(0) as the register file gives it in S_RD0W. With E = e - 3FFFh (-1 to 30), the
// significand's high half shifted right by 30 - E holds the integer part in y[31:1] and the guard bit in y[0]; the bits
// shifted out and the low half are the sticky bit; below 1/2 everything is sticky. The increment (RC, as fst_r32) and the
// sign go through one adder: -(i + inc) = ~i + 1 - inc. PE = guard or sticky, C1 = the increment, as fpu_arith's TOI16 /
// TOI32 give them. Not here: E above 30 (m16: 14), all ones in the integer part of the largest E (the rounding could
// overflow), a significand with no integer bit that is no zero.
// Result: { guard, sticky, ok, C1, PE, increment, integer part of the magnitude } (sq, below: the image)
function [36:0] fist_q; input [79:0] v; input ze; input i16; input [1:0] rc; input [1:0] brk;        // (zshr: a zero)
    reg [14:0] e;
    reg [63:0] m;
    reg [4:0]  sh;
    reg [31:0] y;
    reg        lost, s, tiny, g, st, inc, rng;
    begin
        s    = v[79];
        e    = v[78:64];
        m    = v[63:0];
        tiny = !e[14] && (e[13:1] != 13'h1FFF);                        // below 1/2 (a zero too)
        sh   = 5'd29 - e[4:0];
        // P2i Lab (sq, space only, 2026-12-23): the bits that leave are looked at stage by stage, not under a mask of their own
        y    = m[63:32];
        lost =         (sh[4] && (y[15:0] != 16'd0)); if (sh[4]) y = y >> 16;
        lost = lost || (sh[3] && (y[7:0] != 8'd0));   if (sh[3]) y = y >> 8;
        lost = lost || (sh[2] && (y[3:0] != 4'd0));   if (sh[2]) y = y >> 4;
        lost = lost || (sh[1] && (y[1:0] != 2'd0));   if (sh[1]) y = y >> 2;
        lost = lost || (sh[0] && y[0]);               if (sh[0]) y = y >> 1;
        st   = tiny ? m[63] : ((lost && (brk != 2'd1)) || (m[31:0] != 32'd0));
        if (tiny) y = 32'd0;
        g    = y[0];
        case (rc)
        2'd0:    inc = g && (st || y[1]);                   // nearest even
        2'd1:    inc = s && (g || st);                      // down
        2'd2:    inc = !s && (g || st);                     // up
        default: inc = 1'b0;                                // chop
        endcase
        rng  = !e[14] ||
               (i16 ? ((e[13:4] == 10'd0) && (e[3:0] <= 4'hD) &&
                       !((e[3:0] == 4'hD) && (m[62:49] == 14'h3FFF) && (brk != 2'd2)))
                    : ((e[13:5] == 9'd0) && (e[4:0] <= 5'h1D) &&
                       !((e[4:0] == 5'h1D) && (m[62:33] == 30'h3FFFFFFF) && (brk != 2'd2))));
        fist_q = { g, st, (m[63] && rng) || ze, inc && (brk != 2'd3), g || st, inc, y[31:1] };
    end
endfunction
wire        st_int32 = (d_mfmt == MF_I16) || (d_mfmt == MF_I32);
wire [36:0] st_i     = fist_q(ram_q, rq_zero, d_mfmt == MF_I16, cw[11:10], fistx_break_sim);
`else
wire        st_int32 = 1'b0;
wire [36:0] st_i     = 37'd0;
`endif
// (R29: st_r_ok below, after e_keep)

//------------------------------------------------------------------------------ 486 durations

// duration and concurrent part of an instruction, in half 486 clocks (header): { conc, dur }
function [17:0] dur_of;
    input [3:0] cls; input [3:0] sub; input [2:0] mf; input [1:0] pops; input pm; input esp;
    input [1:0] pc;
    reg [9:0] d;
    reg [7:0] c;
    begin
        d = 10'd6;                                   // 3: FNOP, FFREE, FINCSTP, FDECSTP, FNENI...
        c = 8'd0;
        case (cls)
        CLS_ARITH:
            if (sub[2:1] == 2'b11) begin             // FDIV 73, FIDIV m16 87, m32 85.5; 70
                d = (mf == MF_I16) ? 10'd174 : (mf == MF_I32) ? 10'd171 : 10'd146;
                c = 8'd140;
                if (pc == 2'd0)      begin d = d - 10'd72; c = c - 8'd72; end   // 24 bits: -36
                else if (pc == 2'd2) begin d = d - 10'd22; c = c - 8'd22; end   // 53 bits: -11
            end else if (sub == 4'd1) begin          // FMUL
                case (mf)
                MF_F32:  begin d = 10'd22; c = 8'd16; end      // 11, 8
                MF_F64:  begin d = 10'd28; c = 8'd22; end      // 14, 11
                MF_I16:  begin d = 10'd50; c = 8'd16; end      // FIMUL m16 25, 8
                MF_I32:  begin d = 10'd47; c = 8'd16; end      // FIMUL m32 23.5, 8
                default: begin d = 10'd32; c = 8'd26; end      // ST(i) 16, 13
                endcase
            end else begin                           // FADD, FSUB, FSUBR 10, 7; FIADD m16 24, m32 22.5
                d = (mf == MF_I16) ? 10'd48 : (mf == MF_I32) ? 10'd45 : 10'd20;
                c = 8'd14;
            end
        CLS_CMP: begin                               // FCOM, FUCOM, FTST 4, FCOMPP 5; FICOM 18, 16.5; 1
            d = (mf == MF_I16) ? 10'd36 : (mf == MF_I32) ? 10'd33 : (pops == 2'd2) ? 10'd10 : 10'd8;
            c = 8'd2;
        end
        CLS_LOAD:
            case (mf)
            MF_F32, MF_F64: d = 10'd6;               // 3
            MF_F80:  d = 10'd12;                     // 6
            MF_I16:  begin d = 10'd29;  c = 8'd8;  end   // FILD 14.5, 4
            MF_I32:  begin d = 10'd23;  c = 8'd8;  end   // 11.5, 4
            MF_I64:  begin d = 10'd34;  c = 8'd16; end   // 16.8, 7.8
            MF_BCD:  begin d = 10'd150; c = 8'd15; end   // FBLD 75, 7.7
            default: d = 10'd8;                      // FLD ST(i) 4
            endcase
        CLS_CONST:
            if (sub == 4'd0 || sub == 4'd6) d = 10'd8;   // FLD1, FLDZ 4
            else begin d = 10'd16; c = 8'd4; end         // 8, 2
        CLS_STORE:
            case (mf)
            MF_F32:  d = 10'd14;                     // 7 (zero: 27)
            MF_F64:  d = 10'd16;                     // 8 (zero: 26)
            MF_F80:  d = 10'd12;                     // 6
            MF_I32:  d = (pops == 2'd0) ? 10'd65 : 10'd67;  // FIST 32.4, FISTP 33.4
            MF_I16, MF_I64: d = 10'd67;              // 33.4
            MF_BCD:  d = 10'd350;                    // FBSTP 175
            default: d = 10'd6;                      // FST ST(i) 3
            endcase
        CLS_XCH: d = 10'd8;                          // 4
        CLS_UNARY:
            case (sub)
            4'd0: d = 10'd12;                            // FCHS 6
            4'd1: d = 10'd6;                             // FABS 3
            4'd2: d = 10'd16;                            // FXAM 8
            4'd3: begin d = 10'd171; c = 8'd140; end     // FSQRT 85.5, 70
            4'd4: begin d = 10'd58;  c = 8'd15;  end     // FRNDINT 29.1, 7.4
            4'd5: begin d = 10'd484; c = 8'd4;   end     // F2XM1 242, 2
            4'd6, 4'd7: begin d = 10'd482; c = 8'd4; end // FSIN, FCOS 241, 2
            4'd8: begin d = 10'd582; c = 8'd4;   end     // FSINCOS 291, 2
            4'd9: begin d = 10'd488; c = 8'd140; end     // FPTAN 244, 70
            default: begin d = 10'd38; c = 8'd8; end     // FXTRACT 19, 4
            endcase
        CLS_BINARY:
            case (sub)
            4'd0: begin d = 10'd140; c = 8'd4;  end      // FPREM 70 + 17q/16, 2
            4'd1: begin d = 10'd144; c = 8'd11; end      // FPREM1 72 + 95q/64, 5.5
            4'd2: begin d = 10'd62;  c = 8'd4;  end      // FSCALE 31, 2
            4'd3: begin d = 10'd622; c = 8'd26; end      // FYL2X 311, 13
            4'd4: begin d = 10'd626; c = 8'd26; end      // FYL2XP1 313, 13
            default: begin d = 10'd578; c = 8'd10; end   // FPATAN 289, 5
            endcase
        CLS_CTRL:
            case (sub)
            4'd0: d = esp ? 10'd68 : 10'd34;             // FNINIT 17 (+17)
            4'd1: d = esp ? 10'd48 : 10'd14;             // FNCLEX 7 (+17)
            4'd2: d = 10'd8;                             // FLDCW 4
            4'd6: d = pm ? 10'd68 : 10'd88;              // FLDENV 34 / 44
            4'd7: d = (pm ? 10'd112 : 10'd134) + (esp ? 10'd34 : 10'd0);   // FNSTENV 56 / 67 (+17)
            4'd8: d = pm ? 10'd240 : 10'd262;            // FRSTOR 120 / 131
            4'd9: d = (pm ? 10'd286 : 10'd308) + (esp ? 10'd34 : 10'd0);   // FNSAVE 143 / 154 (+17)
            default: d = esp ? 10'd38 : 10'd6;           // FNSTCW, FNSTSW 3 (+16)
            endcase
        default: ;
        endcase
        dur_of = { c, d };
    end
endfunction
wire [17:0] c_dur = dur_of(c_cls, c_sub, c_mfmt, c_pops, cmd_pm, es_live, pcf);

// note 7: FSIN, FCOS, FSINCOS, FPTAN of |x| > pi/4: n more clocks, n = the quotient bits of
// |x| / (pi/4) (0 for |x| <= pi/4, |x| >= 2^63, zero, denormal, NaN, infinity, unsupported)
function [6:0] pi4_bits; input [79:0] v;
    reg [14:0] e;
    reg        ge;
    begin
        e  = v[78:64];
        ge = (v[63:0] > 64'hC90FDAA22168C234);       // significand above that of pi/4
        if (!v[63] || (e < 15'h3FFE) || (e >= 15'h403E)) pi4_bits = 7'd0;
        else if (e == 15'h3FFE) pi4_bits = { 6'd0, ge };
        else pi4_bits = e[6:0] - 7'h7E + { 6'd0, ge };   // (e - 3FFEh) + ge, e - 3FFEh <= 63
    end
endfunction

// FPREM, FPREM1: extra half clocks for the quotient bits q of the step (header)
// P2i Lab (premtab, timing only, 2026-12-06): q * 95 >> 5 (FPREM1) and q * 17 >> 3 (FPREM) without
// the multiplier, which Quartus put in a DSP block away from the FPU's logic (about 4 ns of the 15 ns
// path from the register RAM to t_dur). For 0 <= q <= 64 (the q of prem_half): q * 95 >> 5 =
// 3q - ceil(q / 32) and q * 17 >> 3 = 2q + floor(q / 8). The simulation compares prem_t with the
// multiplier form for every q from 0 to 64 and both instructions at time 0 ("P2I PREMTAB");
// +p2i_premtab_break (simulation only, a broken version for that check): FPREM1 takes 3q - 1 for
// every q.
reg premtab_break_sim = 1'b0;
function [8:0] prem_t; input [6:0] q; input p1;
    begin
        if (p1) prem_t = { 1'b0, q, 1'b0 } + { 2'd0, q } -
                         (((q == 7'd0) && !premtab_break_sim) ? 9'd0 :
                          ((q <= 7'd32) || premtab_break_sim) ? 9'd1 : 9'd2);
        else    prem_t = { 1'b0, q, 1'b0 } + { 5'd0, q[6:3] };
    end
endfunction
function [8:0] prem_half; input [79:0] x; input [79:0] y; input p1;
    reg [15:0] d;
    reg [6:0]  q;
    begin
        d = { 1'b0, x[78:64] } - { 1'b0, y[78:64] };
        if ((x[78:64] == 15'h7FFF) || (y[78:64] == 15'h7FFF) || !x[63] || !y[63] || d[15]) q = 7'd0;
        else if (d < 16'd64) q = d[6:0] + 7'd1;
        else q = 7'd32 + { 2'd0, d[4:0] };
        prem_half = prem_t(q, p1);
    end
endfunction
// synthesis translate_off
function [8:0] prem_t_mul; input [6:0] q; input p1;   // the former form (premtab check)
    reg [12:0] t;
    begin
        t = p1 ? ({ 6'd0, q } * 13'd95) >> 5 : ({ 6'd0, q } * 13'd17) >> 3;
        prem_t_mul = t[8:0];
    end
endfunction
initial begin : premtab_check
    integer qk, pk, bad;
    if ($test$plusargs("p2i_premtab_break")) premtab_break_sim = 1'b1;
    bad = 0;
    for (pk = 0; pk < 2; pk = pk + 1)
        for (qk = 0; qk <= 64; qk = qk + 1)
            if (prem_t(qk[6:0], pk[0]) != prem_t_mul(qk[6:0], pk[0])) begin
                if (bad == 0)
                    $display("[fpu_core] premtab: q %0d p1 %0d gives %0d, the multiplier form %0d",
                             qk, pk, prem_t(qk[6:0], pk[0]), prem_t_mul(qk[6:0], pk[0]));
                bad = bad + 1;
            end
    if (bad != 0) $fatal(1, "P2I PREMTAB: %0d of 130 quotient values differ from the multiplier form", bad);
    $display("[fpu_core] premtab: the 130 quotient values equal the multiplier form");
end
// synthesis translate_on

reg  [15:0] t_acc;                   // fraction of a half clock
reg  [9:0]  t_half;                  // half 486 clocks since the command (saturates)
reg  [9:0]  t_dur /*verilator public_flat_rd*/;    // duration of the instruction
reg  [7:0]  t_conc /*verilator public_flat_rd*/;   // its concurrent part
reg         t_on;                    // 486 durations for this instruction
reg         es_hold;                 // es when the instruction started
reg         aborted_r;
reg  [24:0] t_idle;                  // t - E while idle or late (saturates at 256 half clocks)
wire [25:0] t_idle_sum = { 1'b0, t_idle } + { 9'd0, t_rate };
localparam [24:0] T_SAT = 25'h1000000;   // 256 half clocks: the pacer's whole credit (128 clocks)
// The command starts the instruction's duration c_take before itself (header): at
// S = t - min(credit, t_idle), the 486's max(tau, E), or at E when the command waited for this
// FPU while it was busy within its duration (t_waited: the CPU waited for E there, the pacer
// absorbed its credit meanwhile; t_idle is then the fraction of the last cycle past E, and the
// time it then ran beyond E when late: at the 486DX2-66 rate an FMUL m32 behind a late FILD
// started 0.76 clock after E without it). Without the pacer (credit 0) or the 486 durations
// (t_rate 0): nothing.
reg         t_waited;
wire [24:0] t_avail    = (t_credit < t_idle) ? t_credit : t_idle;
wire [24:0] c_take     = (t_rate == 17'd0) ? 25'd0 : t_waited ? t_idle : t_avail;
wire [25:0] t_start    = { 1'b0, c_take } + { 9'd0, t_rate };
// 486 time after this cycle beyond the duration (the FPU idle next, or late: t_idle) and
// beyond its part that holds the CPU (the release overshoot: t_over, whatever made the release
// late: the fraction of the cycle, an operand transfer, a result, or c_take beyond the hold).
wire [25:0] t_el       = { t_half_n, t_sum[15:0] };
wire [25:0] t_ov_fpu   = t_el - { t_dur, 16'd0 };
wire [25:0] t_ov_cpu   = t_el - { t_dur - { 2'd0, t_conc }, 16'd0 };
wire        t_rel_now  = (state != S_IDLE) && t_on && !t_rel && x_none && t_free;
reg         t_rel;                   // the CPU released (hold fell) for this instruction
reg         t_done_d;                // t_done in the previous cycle of the instruction
// R14: an instruction that held the CPU to its end (a store: its last unit is taken in its last
// cycle) releases it there: the overshoot is counted in the first idle cycle, from the time
// after the last busy one (t_half, t_acc)
wire        t_rel_end  = (state == S_IDLE) && t_done_d && t_on && !t_rel;
wire [25:0] t_ov_end   = { t_half, t_acc } - { t_dur - { 2'd0, t_conc }, 16'd0 };
reg  [3:0]  t_extra;                 // cmd_extra in half clocks
// a cycle is up to two half clocks (t_rate has 17 bits: a 66 MHz 486 core on an 85 MHz clock)
wire [17:0] t_sum    = { 2'b00, t_acc } + { 1'b0, t_rate };
wire [10:0] t_half_a = { 1'b0, t_half } + { 9'd0, t_sum[17:16] };
wire [9:0]  t_half_n = t_half_a[10] ? 10'h3FF : t_half_a[9:0];                         // after this cycle
wire        t_done   = !t_on || (t_half_n >= t_dur);
// M2 (timing, P2i Lab): t_free (the CPU's release: hold, which the pacer's debt follows in the
// same cycle) without the two adders of t_half_n and of t_conc in front of its comparison.
// t_half_n + t_conc >= t_dur is t_half + c >= t_dur - t_conc, c = t_sum[17:16] the half clocks
// of this cycle (0, 1 or 2: t_acc < 2^16, t_rate < 2^17); where t_half + c saturates at 3FFh it
// is still >= t_dur - t_conc (t_dur <= 3FFh). t_need0 / 1 / 2 hold t_dur - t_conc - 0 / 1 / 2,
// written with t_dur and t_conc (an adjustment adds the same to t_dur and to them: the
// durations stay far below 3FFh, t_dur never wraps); the three comparisons with t_half run
// side by side with the sum that gives c. Simulation switches: +p2i_m2_off, the old t_free;
// +p2i_m2_break, a broken version for the checks: t_need0 for c = 1. The simulation checks at
// every cycle t_need0 = t_dur - t_conc, t_need1 = t_need0 - 1, t_need2 = t_need0 - 2 and the new
// t_free against the old one ("M2-MISMATCH", the first five).
reg m2_off_sim = 1'b0;
reg m2_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_m2_off")) m2_off_sim = 1'b1;
    if ($test$plusargs("p2i_m2_break")) m2_break_sim = 1'b1;
end
// synthesis translate_on
reg  signed [11:0] t_need0, t_need1, t_need2;
wire signed [11:0] t_half_s = $signed({ 2'b00, t_half });
wire        t_free_m2 = (t_sum[17:16] == 2'd0) ? (t_half_s >= t_need0) :
                        (t_sum[17:16] == 2'd1) ? (t_half_s >= (m2_break_sim ? t_need0 : t_need1)) :
                                                 (t_half_s >= t_need2);
wire        t_free_old = ({ 1'b0, t_half_n } + { 3'd0, t_conc }) >= { 1'b0, t_dur };   // before M2
wire        t_free   = m2_off_sim ? t_free_old : t_free_m2;
// synthesis translate_off
integer m2_mis = 0;
always @(posedge clk)
    if (rst_n && ((t_need0 != ($signed({ 2'b00, t_dur }) - $signed({ 4'b0000, t_conc }))) ||
                  (t_need1 != t_need0 - 12'sd1) || (t_need2 != t_need0 - 12'sd2) ||
                  (t_free_m2 != t_free_old))) begin
        m2_mis = m2_mis + 1;
        if (m2_mis <= 5)
            $display("M2-MISMATCH %0d t=%0t t_need0=%0d t_need1=%0d t_need2=%0d t_dur=%0d t_conc=%0d c=%0d free=%0d/%0d",
                     m2_mis, $time, t_need0, t_need1, t_need2, t_dur, t_conc, t_sum[17:16], t_free_m2, t_free_old);
    end
// synthesis translate_on
// a state that ends the instruction: wait for its 486 duration, else idle at once
wire [4:0]  s_fin    = t_done ? S_IDLE : S_FIN;

// R19 (z486, P2i Lab): at Fast, with every exception masked, the next command is taken in the last
// state of an instruction (acc_ok: a state that goes to S_IDLE) instead of the S_IDLE cycle after
// it: one cycle less between two x87 instructions when the next one waits (the CPU sent it while
// this one ran, the usual case in a chain). It is the same as an FPU that finishes a cycle sooner:
// x87_control and the CPU see the command taken, as from S_IDLE. The last states: the write-back
// of an arithmetic or compare instruction, of a register load or a constant (FLD ST(i), FILD,
// FLDZ ...), of FST / FSTP ST(i) (S_OPW at fpu_arith's done, S_WB), FLD m32 / m64 / m80 (S_FCVT),
// and S_FIN (FXCH by renaming; not FLDCW, which writes the control word there). The command sees
// the stack after this cycle (top_c, empty_c: with every exception masked the write-back's pops
// and pushes do not depend on the result's flags), its ST(0) is read at top_c in this cycle, and
// the register written in this cycle (its write lands in the next one) is forwarded there (fwd2);
// a renaming FXCH taken here exchanges the map after this cycle's write (rmap_d). Not with the 486
// durations (the instruction's duration and the pacer's accounting start at the command in S_IDLE)
// nor with an unmasked exception (es_hold, and pops that depend on the result).
wire        acc_masked = (cw[5:0] == 6'h3F);
wire        acc_cls    = (d_cls == CLS_ARITH) || (d_cls == CLS_CMP) || (d_cls == CLS_LOAD) ||
                         (d_cls == CLS_CONST) || ((d_cls == CLS_STORE) && !i_mem);
wire        acc_wb     = (((state == S_OPW) && a_done) || (state == S_WB)) && acc_cls;
wire        acc_fcvt   = (state == S_FCVT) && (d_cls == CLS_LOAD);
wire        acc_fin    = (state == S_FIN) && (d_cls != CLS_CTRL);
// R21: S_CVTW of a load at fpu_arith's done (its write-back, below)
wire        cvtw_wb    = (state == S_CVTW) && a_done && (d_cls == CLS_LOAD) && !r21_off_sim;
// acc_pre: the stack (top_c, empty_c) and the read address follow the last state without the
// conversion's denormal check (an FLD m32 / m64 of a denormal goes on to S_CVT, which does not
// use this cycle's read): the check stays off the RAM address path
// P2i Lab (umx3, the Fast core): also under a control word that leaves an exception unmasked, in
// the write-back of an arithmetic instruction that can raise none (p3_safe, below): its result is
// written and its pops do not depend on its flags, as with every exception masked, and it ends with
// ES as it started (es_hold of the command taken here: es_live, 0). (umx5: and in the write-back of
// an FLD ST(i), or the S_FIN of a renamed FXCH, found safe at its command: its push, or nothing,
// as with every exception masked.)
// (umx10: and in the S_FCVT of an FLD m32 / m64 found safe at its command: its push, as with every
// exception masked; its operand is no denormal, so it does not go on to S_CVT)
// (p3e: p3_safe_as, p3_safe without p3_safe_e: p3_safe_e holds only in a start in the operand state of an
// arithmetic instruction, S_FCVT, S_CVT, S_RD0W or S_RDIW, none of the last states below; the S_FCVT of
// acc_fcvt is a load's. The same value, without p3_safe_e's cone in the stack and RAM address paths.)
// (P2i Lab, regmv: and S_RD0W of a move between registers)
wire        acc_rmv    = (state == S_RD0W) && (rmv_ld || rmv_st);
wire        acc_pre    = !r19_off_sim && (t_rate == 17'd0) && !t_on && !i_spec &&
                         ((acc_masked && (acc_wb || acc_fcvt || acc_fin || cvtw_wb || acc_rmv)) ||
                          (p3_safe_as && (acc_wb || acc_fin || acc_rmv || (acc_fcvt && !umx10_off_sim))));
// P2i Lab (xabsr, timing only, 2026-12-17): acc_ok = acc_pre && !(the conversion's denormal), with fpu_arith's done, the last
// signal of the clock, as the last choice: acc_dn is its value in a clock with a_done, acc_nd without it. Check "P2I XABSR".
wire        acc_mode   = !r19_off_sim && (t_rate == 17'd0) && !t_on && !i_spec;
wire        acc_wbs    = (state == S_WB) && acc_cls;
wire        acc_nd     = acc_mode && ((acc_masked && (acc_wbs || acc_fcvt || acc_fin || acc_rmv)) ||
                                      (p3_safe_as && (acc_wbs || acc_fin || acc_rmv || (acc_fcvt && !umx10_off_sim)))) &&
                         !(acc_fcvt && fden_r && f_cv[81]);                 // (fmtr)
wire        acc_opw    = (state == S_OPW) && acc_cls;
wire        acc_dn     = acc_nd ||
                         (acc_mode && ((acc_masked && (acc_opw || ((state == S_CVTW) && (d_cls == CLS_LOAD) && !r21_off_sim))) ||
                                       (p3_safe_as && acc_opw)));
assign      acc_ok     = a_done ? acc_dn : acc_nd;
// synthesis translate_off
always @(posedge clk)
    if (rst_n && (acc_ok !== (acc_pre && !(acc_fcvt && (d_mfmt != MF_F80) && !f_i && f_cv[81]))))
        $fatal(1, "P2I XABSR MISMATCH: state %0d class %0d done %b: the last state %b, by its old terms %b", state, d_cls, a_done, acc_ok, acc_pre);
// synthesis translate_on
assign      acc_take   = acc_ok && cmd_valid;
// the stack after this cycle's write-back (as S_OPW / S_WB and S_FCVT change it, every exception
// masked)
reg  [2:0]  top_n;
reg  [7:0]  empty_n;
always @(*) begin
    top_n   = top;
    empty_n = empty;
    if (((state == S_FCVT) && (d_cls != CLS_ARITH)) || ((state == S_CVTW) && (r21_break_sim != 3'd1)) ||
        ((state == S_RD0W) && rmv_ld && (regmv_break_sim != 2'd1))) begin
        top_n = top - 3'd1;
        empty_n[top - 3'd1] = 1'b0;
    end else if ((state == S_RD0W) && rmv_st && (regmv_break_sim != 2'd1)) begin      // P2i Lab (regmv)
        empty_n[p_sti] = 1'b0;
        if (d_pops != 2'd0) begin empty_n[top] = 1'b1; top_n = top + 3'd1; end
    end else if ((state == S_OPW) || (state == S_WB) || (state == S_FCVT) || ((state == S_RD0W) && (d_cls == CLS_ARITH))) begin
        case (d_cls)                         // (S_FCVT, S_RD0W: an arithmetic instruction only, for xabs0 below)
        CLS_ARITH: begin
            empty_n[d_dest_sti ? p_sti : top] = 1'b0;
            if (d_pops != 2'd0) begin empty_n[top] = 1'b1; top_n = top + 3'd1; end
        end
        CLS_CMP: begin
            if (d_pops != 2'd0) begin empty_n[top] = 1'b1; top_n = top + 3'd1; end
            if (d_pops == 2'd2) begin empty_n[p_st1] = 1'b1; top_n = top + 3'd2; end
        end
        CLS_LOAD, CLS_CONST: begin
            top_n = top - 3'd1;
            empty_n[top - 3'd1] = 1'b0;
        end
        CLS_STORE: begin                     // FST / FSTP ST(i) (acc_cls)
            if (fault || !e0) empty_n[p_sti] = 1'b0;
            if (d_pops != 2'd0) begin empty_n[top] = 1'b1; top_n = top + 3'd1; end
        end
        default: ;
        endcase
    end
end
// P2i Lab (stkn, timing only, 2026-12-24): what a command found safe, a move and a renaming FXCH ask of the stack behind this cycle's pops and pushes:
// is ST(0) valid, is ST(j) (j: the command's number), is there room for a push. Their answers came out of that stack itself (top_n, empty_n): eight
// gates in front of the issue's. Now sk_s has the marks by their place on the stack of now; a push, no move, one pop and two pops each read their
// own place of it, the register that the state writes counts as valid (sk_m, sk_d), and which of the four it is (sk_k) comes in the last gate.
// Check "P2I STKN": the former answers, in every clock. +p2i_stkn_break=N (simulation only, broken versions for it): 1, the register that the state
// writes keeps its mark; 2, two pops count as one; 3, behind a push ST(j) is looked for where it was.
reg  [1:0]  stkn_break_sim = 2'd0;
wire [2:0]  sk_j  = cmd_fop[2:0];
wire [7:0]  sk_s1 = top[0] ? { empty[0], empty[7:1] } : empty;
wire [7:0]  sk_s2 = top[1] ? { sk_s1[1:0], sk_s1[7:2] } : sk_s1;
wire [7:0]  sk_s  = top[2] ? { sk_s2[3:0], sk_s2[7:4] } : sk_s2;           // [k]: ST(k) is empty now
wire        sk_ow = (state == S_OPW) || (state == S_WB);
wire        sk_rd = (state == S_RD0W) && (regmv_break_sim != 2'd1);
wire        sk_ar = (d_cls == CLS_ARITH) && (sk_ow || (state == S_FCVT) || (state == S_RD0W));
wire        sk_ps = ((state == S_FCVT) && (d_cls != CLS_ARITH)) || ((state == S_CVTW) && (r21_break_sim != 3'd1)) || (sk_rd && rmv_ld) ||
                    (sk_ow && ((d_cls == CLS_LOAD) || (d_cls == CLS_CONST)));
wire        sk_p2 = sk_ow && (d_cls == CLS_CMP) && (d_pops == 2'd2) && (stkn_break_sim != 2'd2);
wire        sk_p1 = (sk_ar || (sk_rd && rmv_st) || (sk_ow && ((d_cls == CLS_STORE) || (d_cls == CLS_CMP)))) && (d_pops != 2'd0) && !sk_p2;
(* keep *) wire [1:0] sk_k = { sk_ps || sk_p2, sk_ps || sk_p1 };          // 0 no move, 1 one pop, 2 two pops, 3 a push
wire        sk_m  = (sk_ar || (sk_rd && rmv_st) || (sk_ow && (d_cls == CLS_STORE) && (fault || !e0))) && (stkn_break_sim != 2'd1);
wire [2:0]  sk_d  = i_sti & {3{(d_cls != CLS_ARITH) || d_dest_sti}};       // the register written: ST(i) or ST(0)
wire        sk_q0 = (sk_d == sk_j);                                        // ...it is ST(j)
wire        sk_q1 = (sk_d == sk_j + 3'd1) && (sk_j != 3'd7);               // ...it is once one register is popped
wire [7:0]  sk_v1 = { 1'b1, sk_s[7:1] };
wire [7:0]  sk_v2 = { 2'b11, sk_s[7:2] };
wire [7:0]  sk_v3 = (stkn_break_sim == 2'd3) ? sk_s : { sk_s[6:0], 1'b0 };
wire        sk_n0 = sk_s[sk_j]  && !(sk_m && sk_q0);
wire        sk_n1 = sk_v1[sk_j] && !(sk_m && sk_q1);
wire        sk_n2 = sk_v2[sk_j];
wire        sk_n3 = sk_v3[sk_j];
wire        xt_sj = !sk_s[sk_j];                                           // ST(j) is valid now
wire        xn_sj = !(sk_k[1] ? (sk_k[0] ? sk_n3 : sk_n2) : (sk_k[0] ? sk_n1 : sk_n0));              // ...and behind this cycle
wire        xt_st0 = !sk_s[0];
wire        xn_st0 = !(sk_k[1] ? (!sk_k[0] && sk_s[2]) : sk_k[0] ? (sk_s[1] && !(sk_m && (sk_d == 3'd1))) : (sk_s[0] && !(sk_m && (sk_d == 3'd0))));
wire        xt_psh = sk_s[7];                                              // ST(7) is empty: a push has room
wire        xn_psh = sk_k[1] ? (!sk_k[0] || sk_s[6]) : (sk_k[0] || (sk_s[7] && !(sk_m && (sk_d == 3'd7))));
// synthesis translate_off
initial if (!$value$plusargs("p2i_stkn_break=%d", stkn_break_sim)) stkn_break_sim = 2'd0;
wire [2:0]  p2i_sk_pt = top + sk_j;
wire [2:0]  p2i_sk_pn = top_n + sk_j;
integer     p2i_sk_n [0:3];
integer     p2i_sk_w = 0, p2i_sk_i;
initial for (p2i_sk_i = 0; p2i_sk_i < 4; p2i_sk_i = p2i_sk_i + 1) p2i_sk_n[p2i_sk_i] = 0;
always @(posedge clk) if (rst_n) begin
    if ({ xt_st0, xt_sj, xt_psh, xn_st0, xn_sj, xn_psh } !== { !empty[top], !empty[p2i_sk_pt], empty[top - 3'd1],
                                                               !empty_n[top_n], !empty_n[p2i_sk_pn], empty_n[top_n - 3'd1] })
        $fatal(1, "P2I STKN MISMATCH: state %0d class %0d top %0d empty %b, behind it %0d %b, ST(%0d): valid %b%b room %b, behind it %b%b %b (move %0d writes %b %0d)", state,
               d_cls, top, empty, top_n, empty_n, sk_j, xt_st0, xt_sj, xt_psh, xn_st0, xn_sj, xn_psh, sk_k, sk_m, sk_d);
    if (cmd_valid && acc_pre && (cmd_fop[7:6] == 2'b11)) begin
        p2i_sk_n[sk_k] = p2i_sk_n[sk_k] + 1;
        if (sk_m && (sk_k[0] ? sk_q1 : sk_q0)) p2i_sk_w = p2i_sk_w + 1;
    end
end
final $display("[fpu_core] stkn coverage: register commands behind no move %0d, one pop %0d, two pops %0d, a push %0d; ST(j) the register written %0d", p2i_sk_n[0],
               p2i_sk_n[1], p2i_sk_n[2], p2i_sk_n[3], p2i_sk_w);
// synthesis translate_on
// P2i Lab (xabs, the Fast core, 2026-12-16): an FXCH ST(i) given while an arithmetic instruction waits for fpu_arith
// (S_OPW: its operands are read, only its result is to come) is done beside it, in its command cycle: it needs neither
// the last state of that instruction nor a state of its own. Before, the FXCH waited in x87_control for that last state,
// took S_FIN, and the next command came a cycle later (the bridge takes a command every two cycles): FADD ; FXCH took 6
// cycles for the 4 of the FADD alone, and Quake has an FXCH behind most of its FADD / FMUL. The stack it sees is the one
// the arithmetic instruction leaves (top_n, empty_n, which depend on its class and its pops only: it ends with its
// result written, every exception masked, or found safe: p3_safe_as, p3_safe_a here). Both registers must be valid
// then (c_xren; else the FXCH waits as before). It exchanges the map at once, so the next command reads the registers
// through the new map with nothing more on its read path; the result to come belongs to the register it had before
// the exchange: its register number is changed with it (xabs_dst: the number of the same slot in the new map), and C1
// is cleared after it (xabs_r). Several FXCH can be done so beside one instruction. Never at the 486 settings (t_rate
// 0 only).
// XABS-CHECK (simulation): the slot written by an instruction with an FXCH done beside it is not the slot of its
// destination when it started. +p2i_xabs_off (simulation): as before; +p2i_xabs_break=N (broken versions for the
// checks): 1 the destination keeps its number, 2 C1 left as the arithmetic instruction sets it, 3 the stack before the
// pops of the arithmetic instruction.
reg       xabs_r;                    // an FXCH was done beside the instruction that runs
reg [2:0] xabs_dst;                  // ...whose destination now has this register number
reg       xabs_off_sim = 1'b0;
reg [1:0] xabs_break_sim = 2'd0;
reg       xabsr_break_sim = 1'b0;    // +p2i_xabsr_break (simulation, a broken version for the check P2I XABSR): an empty ST(i)
// synthesis translate_off
integer   xabs_bv;
initial begin
    if ($test$plusargs("p2i_xabs_off")) xabs_off_sim = 1'b1;
    if ($value$plusargs("p2i_xabs_break=%d", xabs_bv)) xabs_break_sim = xabs_bv[1:0];
    if ($test$plusargs("p2i_xabsr_break")) xabsr_break_sim = 1'b1;
end
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire       xabs_st  = !xabs_off_sim && !r19_off_sim && (t_rate == 17'd0) && !t_on && !i_spec &&
                      (state == S_OPW) && (d_cls == CLS_ARITH) && (acc_masked || p3_safe_as);
`else
wire       xabs_st  = 1'b0;
`endif
// P2i Lab (xabs0, the Fast core, 2026-12-20): ...and already in the operand state of that instruction (S_RD0W of a register form,
// S_FCVT of an m32 / m64 form), the clock before S_OPW. A short FADD / FMUL has only these two clocks, the second of them its last:
// an FXCH right behind it (Quake has one behind most of them) waited in the operand state, was taken at fpu_arith's done and took
// S_FIN, a clock of its own. Nothing reads a register through the map after the operand state, so the exchange is as harmless there:
// both operands are read (ram_q, ram_q2, obuf) and valid, the instruction goes on to S_OPW. Not for a denormal operand (S_CVT: ST(0)
// is read again later), nor under a control word that leaves an exception unmasked. xabs0_b: the state and the class alone, from
// registers, which choose the stack that the FXCH sees (top_n, empty_n); in these states no other command is taken.
// +p2i_xabs0_off (simulation): as before; +p2i_xabs0_break=N (broken versions for the checks): 1 a denormal operand is not looked at,
// 2 the stack before the pops of the arithmetic instruction, 3 ST(i) valid or not.
reg       xabs0_off_sim = 1'b0;
reg [1:0] xabs0_break_sim = 2'd0;
// synthesis translate_off
integer   xabs0_bv;
initial begin
    if ($test$plusargs("p2i_xabs0_off")) xabs0_off_sim = 1'b1;
    if ($value$plusargs("p2i_xabs0_break=%d", xabs0_bv)) xabs0_break_sim = xabs0_bv[1:0];
end
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire       xabs0_b  = !xabs0_off_sim && !xabs_off_sim && !r19_off_sim && !rd2_off_sim && (t_rate == 17'd0) && (d_cls == CLS_ARITH) &&
                      ((state == S_FCVT) || (state == S_RD0W));
wire       xabs0_st = xabs0_b && !t_on && !i_spec && acc_masked && !empty[top] &&
                      ((state == S_FCVT) ? (!f_cv[81] || (xabs0_break_sim == 2'd1)) : (!i_mem && !empty[p_sti]));
`else
wire       xabs0_b  = 1'b0;
wire       xabs0_st = 1'b0;
`endif
// P2i Lab (xabsr): the test of the two registers on the stack that the arithmetic instruction leaves (top_n, empty_n: from
// registers), which is c_xren's while xabs_st holds; c_xren itself takes the stack behind acc_pre, hence behind a_done.
wire       xabs_nw  = (xabs_break_sim == 2'd3) || (xabs0_b && (xabs0_break_sim == 2'd2));
wire [2:0] xabs_top = xabs_nw ? top : top_n;
wire [2:0] xabs_px  = xabs_top + cmd_fop[2:0];
wire       xabs_xr  = cmd_k[3] && (xabs_nw ? xt_st0 : xn_st0) &&                         // (stkn)
                      ((xabs_nw ? xt_sj : xn_sj) || xabsr_break_sim || (xabs0_b && (xabs0_break_sim == 2'd3)));
wire       xabs_ok  = (xabs_st || xabs0_st) && !a_done && xabs_xr;       // (at fpu_arith's done: R19, as before)
wire [2:0] wb_dst   = xabs_r ? xabs_dst : d_dest_sti ? p_sti : top;       // the register of the result to come
wire [2:0] xabs_nd  = (xabs_break_sim == 2'd1) ? wb_dst :
                      (wb_dst == xabs_top) ? xabs_px : (wb_dst == xabs_px) ? xabs_top : wb_dst;      // (umxtwo: c_top, c_px then)
// P2i Lab (xfwe): the register that a last state writes (a command can be taken there), against those that the command reads
wire [2:0] lw_dst  = ((d_cls == CLS_LOAD) || (d_cls == CLS_CONST)) ? p_m1 : (d_cls == CLS_ARITH) ? wb_dst : p_sti;
wire [2:0] lw_top  = (xfwd_break_sim == 2'd3) ? top : top_n;
wire [2:0] lw_px   = lw_top + cmd_fop[2:0];
always @(posedge clk) begin
    eqa_r <= (xfwd_break_sim == 2'd1) ? (lw_dst[1:0] == lw_top[1:0]) : (lw_dst == lw_top);
    eqb_r <= (xfwd_break_sim == 2'd1) ? (lw_dst[1:0] == lw_px[1:0]) : (lw_dst == lw_px);
end
assign top_c   = (acc_pre || (xabs_st && (xabs_break_sim != 2'd3))) ? top_n : top;
assign empty_c = (acc_pre || (xabs_st && (xabs_break_sim != 2'd3))) ? empty_n : empty;
// P2i Lab (xchtwo, timing only, 2026-12-17): FXCH ST(i) by renaming: the test of its two registers and its new map are worked out for
// both stacks that a command can see, the one before and the one behind this cycle's pops and pushes, and fpu_arith's done (in
// acc_pre, the last signal of the clock) chooses between the two results. It stood in front of ST(i)'s number, of two selects out
// of eight and of the places written. Check "P2I XCHTWO". +p2i_xchtwo_break=N (simulation only, broken versions for it): 1, the
// stack before always; 2, the one behind always.
reg [1:0]  xchtwo_break_sim = 2'd0;
// synthesis translate_off
integer    xchtwo_bv;
initial if ($value$plusargs("p2i_xchtwo_break=%d", xchtwo_bv)) xchtwo_break_sim = xchtwo_bv[1:0];
// synthesis translate_on
function [23:0] xch_map;                                         // the map m with the registers a and b exchanged
    input [23:0] m;
    input [2:0]  a;
    input [2:0]  b;
    integer      k;
    begin
        for (k = 0; k < 8; k = k + 1)
            xch_map[3*k +: 3] = (a == k[2:0]) ? m[{ b, 1'b0 } + { 2'd0, b } +: 3]
                              : (b == k[2:0]) ? m[{ a, 1'b0 } + { 2'd0, a } +: 3] : m[3*k +: 3];
    end
endfunction
wire [2:0] xt_px = top   + cmd_fop[2:0];
wire [2:0] xn_px = top_n + cmd_fop[2:0];
(* keep *) wire [23:0] xt_map = xch_map(rmap, top, xt_px);
(* keep *) wire [23:0] xn_map = xch_map(rmap, top_n, xn_px);
(* keep *) wire        xt_xr  = cmd_k[3] && (t_rate == 17'd0) && xt_st0 && xt_sj;                 // (stkn)
(* keep *) wire        xn_xr  = cmd_k[3] && (t_rate == 17'd0) && xn_st0 && xn_sj;
// P2i Lab (umxtwo, timing only, 2026-12-17): the same for a command found safe at its command (umx5, umx9, umx10) and for a move between
// registers (regmv): their tests are made on both stacks, and fpu_arith's done is the last choice up to p3s_take, which goes on to
// the CPU's issue in the same clock: xb_dn and xb_nd tell which stack a clock with the done, and one without, shows. Check "P2I
// UMXTWO". +p2i_umxtwo_break=N (simulation only, broken versions for it): 1, the stack behind the pops and pushes in every clock;
// 2, the done is not looked at.
reg [1:0]  umxtwo_break_sim = 2'd0;
// synthesis translate_off
integer    umxtwo_bv;
initial if ($value$plusargs("p2i_umxtwo_break=%d", umxtwo_bv)) umxtwo_break_sim = umxtwo_bv[1:0];
// synthesis translate_on
wire       u2_pre_nd = acc_mode && ((acc_masked && (acc_wbs || acc_fcvt || acc_fin || acc_rmv)) ||
                                    (p3_safe_as && (acc_wbs || acc_fin || acc_rmv || (acc_fcvt && !umx10_off_sim))));
wire       u2_pre_dn = u2_pre_nd ||
                       (acc_mode && ((acc_masked && (acc_opw || ((state == S_CVTW) && (d_cls == CLS_LOAD) && !r21_off_sim))) ||
                                     (p3_safe_as && acc_opw)));
wire       u2_abs  = xabs_st && (xabs_break_sim != 2'd3);
wire       u2_off  = (r19_break_sim == 3'd2) || (xchtwo_break_sim == 2'd1);
wire       u2_on   = (xchtwo_break_sim == 2'd2) || (umxtwo_break_sim == 2'd1);
(* keep *) wire xb_nd = ((u2_pre_nd || u2_abs || (xabs0_b && (xabs0_break_sim != 2'd2))) && !u2_off) || u2_on;      // (xabs0)
(* keep *) wire xb_dn = ((u2_pre_dn || u2_abs) && !u2_off) || u2_on;
wire       x_behind = (a_done && (umxtwo_break_sim != 2'd2)) ? xb_dn : xb_nd;
// P2i Lab (fopx, timing only, 2026-12-24): WHAT THE COMMAND IS, FOR THE RULES BELOW. This decoder's class came behind the choice between the direct queue's word and
// the bridge's (a far gate with 42 readers) and four gates of its own, in front of the test of the stack and of the CPU's next issue. x87_control decodes the
// two words, both in registers, for these five kinds and chooses last (cmd_k). cmd_u10 is told for an FLD m32 / m64 alone. Check "P2I FOPX": this decoder, in
// every clock. +p2i_fopx_break=N (simulation only, broken versions for it, in x87_control): 1, FST / FSTP ST(i) (DD) are not told; 2, the bridge's word is not chosen.
// synthesis translate_off
wire [4:0] p2i_fk = { (c_cls == CLS_LOAD) && !c_mem, c_cls == CLS_XCH, cmd_fop[10:3] == 8'b001_11_011,
                      (c_cls == CLS_STORE) && !c_mem && (cmd_fop[10:3] != 8'b001_11_011), c_cls == CLS_CONST };
integer    p2i_fk_n = 0, p2i_fk_k;
integer    p2i_fk_c [0:4];
initial for (p2i_fk_k = 0; p2i_fk_k < 5; p2i_fk_k = p2i_fk_k + 1) p2i_fk_c[p2i_fk_k] = 0;
always @(posedge clk) if (rst_n && ((^cmd_fop) !== 1'bx)) begin
    if (cmd_k !== p2i_fk) $fatal(1, "P2I FOPX MISMATCH: the command %03x is %b, by the decoder %b", cmd_fop, cmd_k, p2i_fk);
    if (cmd_u10 && !((c_cls == CLS_LOAD) && c_mem)) $fatal(1, "P2I FOPX MISMATCH: the command %03x is told as a load of a plain number", cmd_fop);
    if (cmd_valid && cmd_ready) begin
        p2i_fk_n <= p2i_fk_n + 1;
        for (p2i_fk_k = 0; p2i_fk_k < 5; p2i_fk_k = p2i_fk_k + 1) if (cmd_k[p2i_fk_k]) p2i_fk_c[p2i_fk_k] <= p2i_fk_c[p2i_fk_k] + 1;
    end
end
final if (p2i_fk_n != 0) $display("[fpu_core] fopx coverage: %0d commands; FLD ST(i) %0d, FXCH %0d, FSTP1 %0d, FST ST(i) %0d, constants %0d", p2i_fk_n, p2i_fk_c[4],
                                  p2i_fk_c[3], p2i_fk_c[2], p2i_fk_c[1], p2i_fk_c[0]);
// synthesis translate_on
wire       ct_ldr  = cmd_k[4];
wire       ct_str  = cmd_k[2] || cmd_k[1];
wire       ct_rm2  = (regmv_break_sim == 2'd2);
wire       xt_two  = xt_sj && xt_psh;                                 // (stkn, above)
wire       xn_two  = xn_sj && xn_psh;
`ifdef P2I_CORE_FAST
wire       ct_cst  = cmd_k[0] && !umx9_off_sim;                      // (fopx)
wire       ct_stu  = ct_str && !umx9_off_sim;
wire       ct_u10  = cmd_u10 && !umx10_off_sim;
wire       xt_u    = (ct_stu && (xt_st0 || cmd_k[2] || umx9_break_sim)) || (ct_cst && (xt_psh || umx9_break_sim)) ||
                     (ct_u10 && (xt_psh || umx10_break_sim));
wire       xn_u    = (ct_stu && (xn_st0 || cmd_k[2] || umx9_break_sim)) || (ct_cst && (xn_psh || umx9_break_sim)) ||
                     (ct_u10 && (xn_psh || umx10_break_sim));
`else
wire       xt_u    = 1'b0;
wire       xn_u    = 1'b0;
`endif
(* keep *) wire xt_safe = !umx5_off_sim && ((ct_ldr && (xt_two || umx5_break_sim)) ||
                                            (cmd_k[3] && (xt_xr || umx5_break_sim)) || xt_u);
(* keep *) wire xn_safe = !umx5_off_sim && ((ct_ldr && (xn_two || umx5_break_sim)) ||
                                            (cmd_k[3] && (xn_xr || umx5_break_sim)) || xn_u);
(* keep *) wire p3s_dn = xb_dn ? xn_safe : xt_safe;
(* keep *) wire p3s_nd = xb_nd ? xn_safe : xt_safe;
assign     p3s_n    = (a_done && (umxtwo_break_sim != 2'd2)) ? p3s_dn : p3s_nd;
assign     c_rmv_ld = regmv_on && ct_ldr && ((x_behind ? xn_two : xt_two) || ct_rm2);
assign     c_rmv_st = regmv_on && ct_str && ((x_behind ? xn_st0 : xt_st0) || ct_rm2);
// synthesis translate_off
integer    p2i_umxtwo_n = 0, p2i_umxtwo_b = 0;
always @(posedge clk)
    if (rst_n && cmd_valid && !xabs0_b && ((^{ c_top, c_px, c_emp, a_done }) !== 1'bx)) begin       // (xabs0_b: top_c is not the stack there)
        if ({ p3s_n, c_rmv_ld, c_rmv_st } !== { p3s_old, c_rmv_ld_old, c_rmv_st_old })
            $fatal(1, "P2I UMXTWO MISMATCH: fop %03x top %0d empty %b: safe %b moves %b%b, before %b %b%b (done %b)", cmd_fop, c_top, c_emp,
                   p3s_n, c_rmv_ld, c_rmv_st, p3s_old, c_rmv_ld_old, c_rmv_st_old, a_done);
        if (xabs_ok && (r19_break_sim != 3'd2) && (xabs_break_sim != 2'd1) &&
            (xabs_nd !== ((wb_dst == c_top) ? c_px : (wb_dst == c_px) ? c_top : wb_dst)))
            $fatal(1, "P2I UMXTWO MISMATCH: the result's register %0d goes to %0d (top %0d, the other %0d)", wb_dst, xabs_nd, c_top, c_px);
        if (p3s_n) begin p2i_umxtwo_n <= p2i_umxtwo_n + 1; if (a_done) p2i_umxtwo_b <= p2i_umxtwo_b + 1; end
    end
final $display("[fpu_core] umxtwo coverage: clocks with a command found safe %0d, at the end of an operation %0d", p2i_umxtwo_n, p2i_umxtwo_b);
// synthesis translate_on
assign     c_xren   = x_behind ? xn_xr : xt_xr;
wire [23:0] xch_new = x_behind ? xn_map : xt_map;
// synthesis translate_off
integer    p2i_xchtwo_n = 0, p2i_xchtwo_b = 0;
wire       p2i_xr_old = (c_cls == CLS_XCH) && (t_rate == 17'd0) && !c_emp[c_top] && !c_emp[c_px];
always @(posedge clk)
    if (rst_n && cmd_valid && !xabs0_b && ((^{ c_top, c_px, c_emp, rmap }) !== 1'bx)) begin
        if ((c_xren !== p2i_xr_old) || (c_xren && (xch_new !== xch_map(rmap, c_top, c_px))))
            $fatal(1, "P2I XCHTWO MISMATCH: FXCH ST(%0d) top %0d: renamed %b map %o, before %b map %o", cmd_fop[2:0], c_top, c_xren, xch_new,
                   p2i_xr_old, xch_map(rmap, c_top, c_px));
        if (c_xren) begin p2i_xchtwo_n <= p2i_xchtwo_n + 1; if (x_behind && (top != top_n)) p2i_xchtwo_b <= p2i_xchtwo_b + 1; end
    end
final $display("[fpu_core] xchtwo coverage: clocks with a renaming FXCH %0d, behind a pop or a push %0d", p2i_xchtwo_n, p2i_xchtwo_b);
// synthesis translate_on
// synthesis translate_off
integer   xabs_n = 0, xabs_bad = 0, xabs_dn = 0;
reg [7:0] xabs_sref;
wire [7:0] xabs_snow = slot({ 5'd0, wb_dst }, rmap);
always @(posedge clk) begin
    if (!xabs_r) xabs_sref <= xabs_snow;
    if (rst_n && cmd_valid && xabs_ok) begin
        xabs_n = xabs_n + 1;
        if (xabs_nd != wb_dst) xabs_dn = xabs_dn + 1;
    end
    if (rst_n && xabs_r && (state == S_OPW) && a_done && (xabs_snow != xabs_sref)) begin
        xabs_bad = xabs_bad + 1;
        if (xabs_bad <= 5)
            $display("XABS-CHECK %0d t=%0t fop %03x: the result goes to slot %0d, its register was slot %0d",
                     xabs_bad, $time, i_fop, xabs_snow, xabs_sref);
    end
end
final $display("[z486] xabs coverage: %0d FXCH done beside an arithmetic instruction (%0d of them moved its result's register)", xabs_n, xabs_dn);
// P2I XABS0 (simulation): an FXCH done in the operand state. The two slots that it exchanges are worked out on their own: the slots of
// ST(0) and ST(i) on the stack that the arithmetic instruction leaves (its pops alone, both registers valid then). When that
// instruction ends, the numbers of the two registers must name the exchanged slots, unless more FXCH came meanwhile; the
// instruction goes from its operand state to S_OPW, with no done of fpu_arith in the operand state.
integer    p2i_xa0_n = 0, p2i_xa0_p = 0;
reg        p2i_xa0_v = 1'b0, p2i_xa0_d = 1'b0;
reg  [2:0] p2i_xa0_t, p2i_xa0_x;
reg  [2:0] p2i_xa0_s0, p2i_xa0_s1;
wire [2:0] p2i_xa0_top = top + ((d_pops != 2'd0) ? 3'd1 : 3'd0);
wire [2:0] p2i_xa0_px  = p2i_xa0_top + cmd_fop[2:0];
wire [7:0] p2i_xa0_emp = (d_pops != 2'd0) ? (empty | (8'd1 << top)) : empty;
always @(posedge clk) begin
    p2i_xa0_d <= rst_n && cmd_valid && cmd_ready && xabs0_b;
    if (rst_n && cmd_valid && cmd_ready && xabs0_b) begin
        p2i_xa0_n <= p2i_xa0_n + 1;
        if (d_pops != 2'd0) p2i_xa0_p <= p2i_xa0_p + 1;
        p2i_xa0_v  <= 1'b1;
        p2i_xa0_t  <= p2i_xa0_top;
        p2i_xa0_x  <= p2i_xa0_px;
        p2i_xa0_s0 <= rmap[3*p2i_xa0_top +: 3];
        p2i_xa0_s1 <= rmap[3*p2i_xa0_px +: 3];
        if (a_done || (c_cls != CLS_XCH) || p2i_xa0_emp[p2i_xa0_top] || p2i_xa0_emp[p2i_xa0_px])
            $fatal(1, "P2I XABS0 MISMATCH: command %03x taken in the operand state of %03x: done %b, class %0d, top %0d after it, empty %b", cmd_fop, i_fop,
                   a_done, c_cls, p2i_xa0_top, p2i_xa0_emp);
    end else if (!rst_n || (cmd_valid && cmd_ready)) p2i_xa0_v <= 1'b0;
    if (rst_n && p2i_xa0_d && (state != S_OPW))
        $fatal(1, "P2I XABS0 MISMATCH: %03x with an FXCH done beside it goes to state %0d", i_fop, state);
    if (rst_n && p2i_xa0_v && ((rmap[3*p2i_xa0_t +: 3] !== p2i_xa0_s1) || (rmap[3*p2i_xa0_x +: 3] !== p2i_xa0_s0)))
        $fatal(1, "P2I XABS0 MISMATCH: registers %0d and %0d have the slots %0d and %0d, %0d and %0d before the exchange", p2i_xa0_t, p2i_xa0_x,
               rmap[3*p2i_xa0_t +: 3], rmap[3*p2i_xa0_x +: 3], p2i_xa0_s0, p2i_xa0_s1);
    if (rst_n && p2i_xa0_v && (state == S_OPW) && a_done && (top + ((d_pops != 2'd0) ? 3'd1 : 3'd0) != p2i_xa0_t))
        $fatal(1, "P2I XABS0 MISMATCH: the top is %0d when %03x ends, %0d expected", top, i_fop, p2i_xa0_t);
end
final $display("[z486] xabs0 coverage: %0d FXCH done in the operand state (%0d of them behind a pop)", p2i_xa0_n, p2i_xa0_p);
// synthesis translate_on

//------------------------------------------------------------------------------ memory interface

assign cmd_ready = (state == S_IDLE) || (a_done ? acc_dn : (acc_nd || ((xabs_st || xabs0_st) && xabs_xr)));       // acc_ok || xabs_ok (P2i Lab, xabs, xabsr, xabs0)
// synthesis translate_off
always @(posedge clk)
    if (rst_n && ((cmd_ready !== ((state == S_IDLE) || acc_ok || xabs_ok)) || (xabs_st && (r19_break_sim != 3'd2) && (c_xren !== xabs_xr))))
        $fatal(1, "P2I XABSR MISMATCH: ready %b (idle %b, in a last state %b), an exchange beside the arithmetic %b %b", cmd_ready,
               state == S_IDLE, acc_ok, c_xren, xabs_xr);
// synthesis translate_on
assign cmd_idle  = (state == S_IDLE);
assign busy      = (state != S_IDLE);
assign es        = (state == S_IDLE) ? es_live : es_hold;
assign es_h      = es_hold;                                              // (rdylast)
// the CPU may go on once the operand is transferred and only the concurrent part is left
assign hold      = busy && !(t_on && x_none && t_free);
// (after the release of the CPU: until then the overshoot is in t_over)
assign late      = busy && t_on && t_rel && (t_half >= t_dur);
assign aborted   = aborted_r;
// for the pacer's synchronization at FWAIT and the status reads (header): t_idle, 0 while busy
// within the duration; it grows in this cycle when idle (a command taken now ends it, a cycle
// the pacer counts as the command's) or late
assign t_lim      = t_idle;
assign t_lim_grow = (state == S_IDLE) || (t_idle != 25'd0);
// With 486 durations, a memory operand is taken from the second cycle after the command on, as
// when S_DEC came first (ld_first: the S_LDIN cycle right after the command, c_go): on the 80386
// route of x87_control, ld_ready low keeps BUSY# active in that cycle, and the pacer's accounting
// of an x87 instruction (pace486: the ESC that waits for BUSY#, then the FPU's hold) needs it:
// without it a FILD m16 + FSTP ST loop ran at 29.03 486DX-33 clocks for 29.5 (p2i_x87_one).
// At Fast (t_on = 0) the operand is taken at once. The operand of a direct command comes with the
// command (cmd_ld, R15; no BUSY# is sampled for it): it is in obuf from the cycle after the
// command (x_left = 0), so the CPU's release can come from that cycle on (hold, t_rel_now),
// as soon as the instruction's own duration allows it (R14 measured the cycle that S_LDIN added
// as FLD m32 beyond its 3 clocks at the 486DX2-66 rate).
reg         ld_first;
assign ld_ready  = ((state == S_LDIN) && !(ld_first && t_on)) ||
                   ((state == S_EIN) && (e_n == 3'd0) && !e_end);
wire   ld_take   = ld_valid && ld_ready;
assign st_valid  = ((state == S_STOUT) && x_more) ||
                   ((state == S_EOUT) && e_n[2]);
(* keep = 1 *) wire st_more = (x_left[1:0] != 2'd0);                            // P2i Lab (stvd): this answer's own compare
assign st_vdat   = (state == S_STOUT) && st_more;
assign st_data   = obuf[31:0];                                    // (ebuf: an environment's image too)
assign st_skip   = st_skip_r;
wire   st_take   = (state == S_STOUT) && st_ack && x_more;

// P2i Lab (moff, timing only, 2026-12-20): x_left (mcnt; m_off before) is written here alone. A command starts the count (an operand that comes with it is
// transferred already); every unit moves it, and nothing else before a store's first unit: the writes of 0 on the ways into S_STOUT
// and S_EOUT are gone. The CPU's st_ack (behind its stall) stands last, in the enable. In the clock of a cancel the count may move:
// the FPU is idle behind it, and only a command looks at the count again. Check "P2I MOFF" (simulation): 0 when a store begins;
// +p2i_moff_break=1 (a broken version for it): a command without an operand leaves the count alone.
reg        moff_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_moff_break")) moff_break_sim = 1'b1;
reg        p2i_mo_st = 1'b0;
always @(posedge clk) begin
    p2i_mo_st <= (state == S_STOUT) || (state == S_EOUT);
    if (rst_n && !p2i_mo_st && ((state == S_STOUT) || (state == S_EOUT)) && (p2i_off != 7'd0))
        $fatal(1, "P2I MOFF MISMATCH: a store begins with %0d bytes sent (fop %03x)", p2i_off, i_fop);
end
// synthesis translate_on
wire       m_cmd = cmd_valid && ((state == S_IDLE) || acc_ok) && !(moff_break_sim && !c_opnd);
wire       m_stu = st_valid && !m_cmd;
wire       m_any = m_cmd || ld_take;
always @(posedge clk)
    if (m_any || (m_stu && st_ack))
        x_left <= m_cmd ? (c_opnd ? 5'd0 : c_units) : x_left - 5'd1;
// synthesis translate_off
reg        p2i_mv = 1'b0;                        // a command came
int        p2i_mc_n = 0, p2i_mc_w = 0;
always @(posedge clk) begin
    if (m_any || (m_stu && st_ack)) p2i_off <= m_cmd ? (c_opnd ? c_bytes : 7'd0) : p2i_off + { 4'd0, p2i_ub };
    if (!rst_n) p2i_mv <= 1'b0; else if (m_cmd) p2i_mv <= 1'b1;      // (a command at the port during a reset: nobody reads what it leaves)
    if (rst_n && p2i_mv) begin
        if ((x_none !== (p2i_off >= p2i_byt)) || (!x_none && (unit4 !== p2i_u4)))
            $fatal(1, "P2I MCNT MISMATCH: %0d units left, the last one a word: %b; before %0d of %0d bytes", x_left, x_tail, p2i_off, p2i_byt);
        if (((state == S_LDIN) || (state == S_STOUT)) && ((x_more !== (p2i_off < p2i_byt)) || (x_last !== (p2i_off + { 4'd0, p2i_ub } >= p2i_byt))))
            $fatal(1, "P2I MCNT MISMATCH: an operand's unit: %0d left, before %0d of %0d bytes", x_left, p2i_off, p2i_byt);
        if ((state == S_EIN) && ((e_end !== (e_k >= p2i_byt)) || (((e_n == 3'd0) && !e_end) !== ((e_n == 3'd0) && (p2i_off < p2i_byt))) || (!e_end && (p2i_ub !== 3'd4) && ld_take)))
            $fatal(1, "P2I MCNT MISMATCH: byte %0d of an image that is loaded, %0d wait; before %0d of %0d bytes", e_k, e_n, p2i_off, p2i_byt);
        if ((state == S_EOUT) && ((e_end !== (e_k >= p2i_byt)) || (e_n[2] !== (e_n >= p2i_ub)) || (e_n[2] && (p2i_ub !== 3'd4)) ||
                                  ((e_end && (e_n == 3'd0)) !== ((p2i_off >= p2i_byt) && (e_n == 3'd0)))))
            $fatal(1, "P2I MCNT MISMATCH: byte %0d of an image that is stored, %0d wait; before %0d of %0d bytes", e_k, e_n, p2i_off, p2i_byt);
        if (ld_take || (st_valid && st_ack)) begin p2i_mc_n <= p2i_mc_n + 1; if (!unit4) p2i_mc_w <= p2i_mc_w + 1; end
    end
end
final if (p2i_mc_n != 0) $display("[fpu_core] mcnt coverage: %0d units, %0d of them words", p2i_mc_n, p2i_mc_w);
// synthesis translate_on

//------------------------------------------------------------------------------ control

// fpu_arith operation of an arithmetic instruction (reg field)
wire [4:0] arith_op = (d_sub[2:1] == 2'b00) ? (d_sub[0] ? A_MUL : A_ADD) :
                      (d_sub[2:1] == 2'b10) ? A_SUB : A_DIV;
// ...of an arithmetic or compare instruction
wire [4:0] ac_op = (d_cls == CLS_CMP) ? ((d_sub == 4'd1) ? A_UCMP : A_CMP) : arith_op;
// memory operand to extended: conversion op
wire [4:0] cvt_op = (d_mfmt == MF_F32) ? A_FROMF32 : (d_mfmt == MF_F64) ? A_FROMF64 : A_FROMI;
// store conversion op
wire [4:0] st_op = (d_mfmt == MF_F32) ? A_TOF32 : (d_mfmt == MF_F64) ? A_TOF64 :
                   (d_mfmt == MF_I16) ? A_TOI16 : (d_mfmt == MF_I32) ? A_TOI32 : (d_mfmt == MF_BCD) ? A_TOIU : A_TOI64;

// P2i Lab (umx2): a memory store started ahead of its destination check (i_spec) waits in S_WB
// with its result and its flags for spec_go (spec_res); spec_stop: S_WB's write-back (wb_store)
// would stop it, as it gives st_skip_r there: an unmasked exception, nothing stored. x87_unit
// takes such stores under a control word that leaves an exception unmasked and drops a store that
// would stop before anything changes; the 80386 routine then runs it through the port cycles.
// P2i Lab (umx13, the Fast core, 2026-12-14): an exact or R29-rounded FST / FSTP m32 / m64 (st_ex: its image is in obuf
// from S_RD0W on, no fpu_arith, no flag term) holds its result already in S_OPW: spec_res from there, one cycle sooner (the
// CPU's held store word goes on a cycle earlier; the store still waits in S_WB for spec_go). spec_stop is 0 for it (below).
// +p2i_umx13_off (simulation): from S_WB only, as before; +p2i_umx13_break (a broken version for the checks): every store
// in S_OPW, its stop the flag terms of the cycle before (fpu_arith's rounding not done).
reg    umx13_off_sim = 1'b0;
reg    umx13_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx13_off")) umx13_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx13_break")) umx13_break_sim = 1'b1;
end
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire   u13_opw  = !umx13_off_sim && (t_rate == 17'd0) && (state == S_OPW) && (st_ex || umx13_break_sim);
wire   u13_stop = !umx13_off_sim && !umx13_break_sim && (t_rate == 17'd0) && st_ex;
`else
wire   u13_opw  = 1'b0;
wire   u13_stop = 1'b0;
`endif
assign spec_res  = ((state == S_WB) || u13_opw) && i_spec && e_stm_r;                       // (stmem)
(* keep *) wire spec_sx_k = (state == S_WB) || u13_opw;                                      // (strel)
assign spec_sx   = spec_sx_k;
assign spec_sa   = i_spec && e_stm_r && !es_hold;
// P2i Lab (umx3, the Fast core): p3_safe, the instruction running is an arithmetic one (FADD, FSUB,
// FSUBR, FMUL, FDIV, FDIVR and their P / memory / integer forms) whose fpu_arith operation can give
// no exception but PE (fpu_arith's p3ok, from the cycle after its start), with PE masked: it ends
// with its result written and ES as it was when it started. Its stack check is over: fpu_arith runs
// only for valid operands (S_OPW); a stack fault goes to S_WB with fault set, where p3ok is an older
// operation's and is not looked at. x87_control and x87_unit then let the next x87 instruction's
// command go under a control word that leaves an exception unmasked, as the queue does under a
// masked one (that command runs once this instruction is over: taken in its last state, R19's
// acc_pre above, or in S_IDLE). Not when an exception was pending as it started (es_hold: IGNNE#
// lets an instruction run then; x87_control's p3_quiet needs error_n anyway). +p2i_umx3_off
// (simulation): 0, as before; +p2i_umx3_break (simulation, a broken version for the checks): p3ok
// is not looked at.
// P2i Lab (umx5): also an FLD ST(i) or a renamed FXCH found safe at its command (p3s_r), from the
// cycle after it to its end (S_WB, S_FIN: R19 takes the next command there too): it ends with its
// push or its exchange and ES as it started.
`ifdef P2I_CORE_FAST
reg umx3_off_sim = 1'b0;
reg umx3_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx3_off")) umx3_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx3_break")) umx3_break_sim = 1'b1;
end
// synthesis translate_on
wire   p3_safe_a = !umx3_off_sim && (t_rate == 17'd0) && cw[5] && !es_hold && (d_cls == CLS_ARITH) &&
                   ((state == S_OPW) || ((state == S_WB) && !fault)) && (a_p3ok || umx3_break_sim);
wire   p3_safe_s = !umx3_off_sim && (t_rate == 17'd0) && !es_hold && p3s_r && (state != S_IDLE);
// P2i Lab (umx12, the Fast core, 2026-12-14): p3_safe_e, the same in the cycle fpu_arith starts an arithmetic
// instruction (R14-lite's e_start, every start of one at Fast: its operands are valid then), from the value fpu_arith's
// p3ok takes on that edge (p3ok_now): one cycle sooner than p3_safe_a, which reads the registered p3ok from the next
// cycle on. +p2i_umx12_off (simulation): as before; +p2i_umx12_break (a broken version for the checks): the operands
// are not looked at.
reg    umx12_off_sim = 1'b0;
reg    umx12_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx12_off")) umx12_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx12_break")) umx12_break_sim = 1'b1;
end
// synthesis translate_on
// (p3e: the operand test is p3e_ok, below, equal to fpu_arith's p3ok_now in every e_start cycle)
wire   p3e_ok;
wire   p3_safe_e = !umx12_off_sim && !umx3_off_sim && (t_rate == 17'd0) && cw[5] && !es_hold &&
                   (d_cls == CLS_ARITH) && e_start && (p3e_ok || umx12_break_sim);
assign p3_safe   = p3_safe_a || p3_safe_s || p3_safe_e;
assign p3_safe_as = p3_safe_a || p3_safe_s;
// P2i Lab (umx11, the Fast core, 2026-12-14): p3s_take, the command taken in this cycle (cmd_valid, in S_IDLE or
// R19's last state) is one found safe at its command (p3s_n, which p3s_r takes on this edge): p3_safe_s holds
// from the next cycle on. x87_control's p3_quiet takes it in this cycle already. Its ES hold is 0 then
// (es_hold <= es_live, and x87_control looks at error_n). +p2i_umx11_off (simulation): not given;
// +p2i_umx11_break (a broken version for the checks): every command taken is given.
reg    umx11_off_sim = 1'b0;
reg    umx11_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx11_off")) umx11_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx11_break")) umx11_break_sim = 1'b1;
end
// synthesis translate_on
// (xabs: an FXCH done beside an arithmetic instruction found safe, which goes on: p3_safe_a holds from the next cycle)
// (umxtwo: for a clock with fpu_arith's done and for one without; at the done no FXCH goes beside an arithmetic instruction)
wire   p3t_on  = !umx11_off_sim && !umx3_off_sim && (t_rate == 17'd0) && cmd_may;       // (p3drop: x87_control takes the drop into account)
wire   p3t_abs = xabs_st && xabs_xr;
(* keep *) wire p3t_dn = p3t_on && ((state == S_IDLE) || acc_dn) && (p3s_dn || umx11_break_sim);
(* keep *) wire p3t_nd = p3t_on && ((state == S_IDLE) || acc_nd || p3t_abs) && (p3s_nd || umx11_break_sim) && (!p3t_abs || p3_safe_a);
assign p3s_take  = a_done ? p3t_dn : p3t_nd;
// synthesis translate_off
always @(posedge clk)
    if (rst_n && cmd_valid && ((^{ c_top, c_px, c_emp, a_done }) !== 1'bx) &&
        (p3s_take !== (!umx11_off_sim && !umx3_off_sim && (t_rate == 17'd0) && cmd_valid && cmd_ready &&
                       (p3s_n || umx11_break_sim) && (!xabs_ok || p3_safe_a))))
        $fatal(1, "P2I UMXTWO MISMATCH: a safe command taken %b (done %b: %b %b), before %b", p3s_take, a_done, p3t_dn, p3t_nd, !p3s_take);
// synthesis translate_on
`else
wire   p3_safe_a = 1'b0;
assign p3_safe   = 1'b0;
assign p3_safe_as = 1'b0;
assign p3s_take  = 1'b0;
`endif
// P2i Lab (umx3s, the Fast core): p3_res0, p3_safe, and the instruction's result is ST(0) once it is
// over (written to ST(0) with no pop: the memory forms, FADD ST(0), ST(i)...; or to ST(1) with a pop:
// FADDP ST(1), ST(0)...), with OM and UM masked. A store of ST(0) to an m32, m64 or m80 float (FST,
// FSTP) right after it can then raise no unmasked exception: its source is a number (p3ok: no NaN,
// not empty, so no IE and no stack fault), OE and UE are masked, and PE does not stop a store
// (spec_stop below). x87_unit lets such a store go on before its result (st_release). With OM
// unmasked (the C runtimes' 0x1332) the store still waits for it. +p2i_umx3st_break (simulation, a
// broken version for the checks): the result's register and the masks are not looked at.
`ifdef P2I_CORE_FAST
reg umx3st_break_c = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_umx3st_break")) umx3st_break_c = 1'b1;
// synthesis translate_on
// P2i Lab (umx14, the Fast core, 2026-12-14): p3_res0 also when the FPU is idle (S_IDLE) with no exception pending,
// OM and UM masked, ST(0) valid and holding a number whose tag is valid or zero (plain_s, per RAM slot: set by each
// register write from the tag of the value written; denormals, unsupported formats, infinities and NaNs are not
// plain), with no write to its slot landing in this cycle and no other command than a store given to the core in it
// (an FXCH taken in S_IDLE renames ST(0) at its end; a store given then is the one x87_unit holds). A float store
// of ST(0) that comes next (FST, FSTP m32, m64,
// m80) can then raise no unmasked exception: IE needs a NaN, an empty register or an unsupported operand, OE and UE
// are masked, PE does not stop a store. x87_unit lets it go on at once (st_early), as under a masked control word:
// the stores after a store, a load or an exchange (WinPlay3's FST m32 after FSTP m32 took 13 cycles, 9 masked).
// plain_s is cleared at reset (a slot never written is not plain). +p2i_umx14_off (simulation): as before;
// +p2i_umx14_break (simulation, a broken version for the checks): plain_s is not looked at (a store of a NaN let
// go: UMX3-STCHECK).
reg umx14_off_sim = 1'b0;
reg umx14_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_umx14_off")) umx14_off_sim = 1'b1;
    if ($test$plusargs("p2i_umx14_break")) umx14_break_sim = 1'b1;
end
// synthesis translate_on
reg  [7:0] plain_s;
wire [3:0] wd_z   = zc(ram_wd[63:0]);                                  // (zshr)
wire       wd_e0  = (ram_wd[78:64] == 15'd0);
wire [1:0] p3c_wd = { p3n(ram_wd), wd_e0 && (&wd_z) };                 // the class of the value written (p3csrc, below)
wire       u14_pl = p3c_wd[0] || (ram_wd[63] && !wd_e0 && !(&ram_wd[78:64]));        // its tag is valid or zero
always @(posedge clk)
    if (!rst_n)
        plain_s <= 8'd0;
    else if (ram_we && (ram_wa_s[7:3] == 5'd0))
        plain_s[ram_wa_s[2:0]] <= u14_pl;
wire [7:0] u14_st0 = slot({ 5'd0, top }, rmap);
// (rmapd: the write to ST(0)'s slot told by its register's number: they are the same thing but behind an exchange, which goes to S_FIN)
wire       u14_wr  = ram_we && (ram_wa[7:3] == 5'd0) && ((sp_brk == 6'd37) ? (ram_wa[1:0] == top[1:0]) : (ram_wa[2:0] == top));
// synthesis translate_off
always @(posedge clk) if (rst_n && (state == S_IDLE) && (r19_break_sim == 3'd0) && (u14_wr !== (ram_we && (ram_wa_s == u14_st0))))
    $fatal(1, "P2I RMAPD MISMATCH: a write to register %02x, slot %02x, while ST(0) is %0d, slot %02x: %b", ram_wa, ram_wa_s, top, u14_st0, u14_wr);
// synthesis translate_on
wire   p3_res0_i = !umx14_off_sim && (t_rate == 17'd0) && (state == S_IDLE) && !es_live && om && um &&
                   !empty[top] && !u14_wr && !(cmd_valid && (c_cls != CLS_STORE)) &&
                   (plain_s[u14_st0[2:0]] || umx14_break_sim);
assign p3_res0 = (p3_safe_a &&
                  ((om && um && (d_dest_sti ? (i_sti == ((d_pops != 2'd0) ? 3'd1 : 3'd0)) : (d_pops == 2'd0))) ||
                   umx3st_break_c)) || p3_res0_i;
`else
wire   p3_res0_i = 1'b0;
assign p3_res0 = 1'b0;
`endif
// P2i Lab (umx6, the Fast core, 2026-12-11): p3_push_ok, p3_safe_a, and a push right after this
// instruction (an FLD m32 / m64 queued behind it: x87_control) finds its register empty: the
// instruction pops (its pop empties the old ST(0), the register that push then takes), or ST(7) is
// empty now (an arithmetic instruction writes only ST(0) or an ST(i) among its valid operands: an
// empty ST(7) stays empty).
`ifdef P2I_CORE_FAST
assign p3_push_ok = p3_safe_a && ((d_pops != 2'd0) || empty[p_m1]);
`else
assign p3_push_ok = 1'b0;
`endif
// UMX6-CHECK (simulation): an FLD m32 / m64 that x87_control found safe (cmd_u6 at its command)
// whose operand state finds an exception: a denormal (DE), a signaling NaN (IE) or a full ST(7)
// (stack overflow). The next x87 instruction may have gone before it ended.
// synthesis translate_off
reg     i_u6 = 1'b0;
integer umx6_bad = 0;
always @(posedge clk) begin
    if (cmd_valid && ((state == S_IDLE) || acc_ok))
        i_u6 <= cmd_u6;
    if (rst_n && i_u6 && (state == S_FCVT) && (d_cls == CLS_LOAD) &&
        (f_cv[81] || f_cv[80] || !empty[p_m1])) begin
        umx6_bad = umx6_bad + 1;
        if (umx6_bad <= 5)
            $display("UMX6-CHECK %0d t=%0t fop %03x: an FLD found safe raises %s",
                     umx6_bad, $time, i_fop, f_cv[81] ? "DE" : f_cv[80] ? "IE (signaling NaN)" : "IE (stack overflow)");
    end
end
// synthesis translate_on
// spec_stop takes its flag terms from a register (spec_stopf_r): the terms of the cycle before,
// whose inputs S_WB holds. The format, st_ex and the control word are set before S_OPW, and S_OPW
// goes to S_WB in the cycle of fpu_arith's done, early or not, whose flags fpu_arith then holds
// (R20); an m80 store goes to S_WB from its operand state, with no flag term. So the register
// gives S_WB's own stop from its first cycle on (UMX2-MISMATCH below), and fpu_arith's rounding
// (the early flags) is no longer in front of the CPU's stall (x87_unit: st_release, store_hold).
// A stack fault is set as S_WB starts: that term stays direct. +p2i_umx2r_break (simulation, a
// broken version for the check): the flag terms as they were before the instruction (taken in
// S_IDLE). (Terms one cycle later than spec_stopf_r still gave S_WB's own stop in every check.)
wire       spec_stopf = (d_mfmt == MF_F80) ? 1'b0 :
                        (d_mfmt == MF_BCD) ? (a_ie && !im) :
                        st_ex ? 1'b0 :
                        ((a_ie && !im) || (a_oe && !om && (st_op == A_TOF32 || st_op == A_TOF64)) ||
                         (a_ue && !um && (st_op == A_TOF32 || st_op == A_TOF64)));
reg        spec_stopf_r, spec_stopf_i;
reg        umx2r_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_umx2r_break")) umx2r_break_sim = 1'b1;
// synthesis translate_on
always @(posedge clk) begin
    spec_stopf_r <= spec_stopf;
    if (state == S_IDLE)
        spec_stopf_i <= spec_stopf;
end
assign spec_stop = fault ? !im : u13_stop ? 1'b0 : (umx2r_break_sim ? spec_stopf_i : spec_stopf_r);
// synthesis translate_off
integer umx2_mis = 0;
always @(posedge clk)
    if (rst_n && spec_res && (spec_stop != (fault ? !im : spec_stopf))) begin
        umx2_mis = umx2_mis + 1;
        if (umx2_mis <= 5)
            $display("UMX2-MISMATCH %0d t=%0t spec_stop=%0d, the write-back's stop=%0d",
                     umx2_mis, $time, spec_stop, fault ? !im : spec_stopf);
    end
// P2i Lab (umx5): UMX5-CHECK, an FLD ST(i) or FXCH found safe at its command (p3s_r) whose write-back
// finds a stack fault (an empty ST(i), a full ST(7); FXCH: an empty register, on its S_WB path)
// (umx9: an FST / FSTP ST(i) with an empty ST(0), not FSTP1; a constant with a full ST(7). umx10: an
// FLD m32 / m64 whose S_FCVT finds a full ST(7), a signaling NaN or a denormal)
integer umx5_bad = 0;
always @(posedge clk)
    if (rst_n && p3s_r &&
        (((state == S_WB) &&
          (((d_cls == CLS_LOAD) && !i_mem && (empty[p_sti] || !empty[top - 3'd1])) ||
           ((d_cls == CLS_XCH) && (e0 || ei)) ||
           ((d_cls == CLS_STORE) && !i_mem && empty[top] && !i_fstp1) ||
           ((d_cls == CLS_CONST) && !empty[top - 3'd1]))) ||
         ((state == S_FCVT) && (d_cls == CLS_LOAD) && i_mem &&
          (!empty[top - 3'd1] || (((d_mfmt == MF_F32) || (d_mfmt == MF_F64)) && (f_cv[80] || f_cv[81])))))) begin
        umx5_bad = umx5_bad + 1;
        if (umx5_bad <= 5)
            $display("UMX5-CHECK %0d t=%0t fop %03x: an FLD ST(i) / FXCH found safe finds a stack fault",
                     umx5_bad, $time, i_fop);
    end
// P2i Lab (umx11, umx12): UMX11-CHECK, a command given as safe in the cycle it is taken (p3s_take) that p3s_r
// does not hold the next cycle; UMX12-CHECK, an arithmetic instruction given as safe in its start cycle (p3_safe_e)
// whose fpu_arith p3ok is 0 the next cycle. Coverage counts (umx9, umx10: commands taken found safe at their command
// by their rule; umx11: p3s_take; umx12: the cycles p3_safe_e alone gives p3_safe) at the end of the run.
integer umx11_bad = 0, umx12_bad = 0, umx9_cov = 0, umx10_cov = 0, umx11_cov = 0, umx12_cov = 0;
integer umx13_cov = 0, umx14_cov = 0;
reg     p3s_take_d = 1'b0, p3e_d = 1'b0;
`ifdef P2I_CORE_FAST
wire    p3e_now = p3_safe_e;
wire    p3e_new = p3_safe_e && !p3_safe_a && !p3_safe_s;
`else
wire    p3e_now = 1'b0;
wire    p3e_new = 1'b0;
`endif
always @(posedge clk) begin
    p3s_take_d <= rst_n && p3s_take && cmd_valid;
    p3e_d      <= rst_n && p3e_now;
    if (rst_n && p3s_take_d && !(p3s_r || (xabs_r && p3_safe))) begin
        umx11_bad = umx11_bad + 1;
        if (umx11_bad <= 5)
            $display("UMX11-CHECK %0d t=%0t fop %03x: a command given as safe when taken is not found safe", umx11_bad, $time, i_fop);
    end
    if (rst_n && p3e_d && !a_p3ok) begin
        umx12_bad = umx12_bad + 1;
        if (umx12_bad <= 5)
            $display("UMX12-CHECK %0d t=%0t fop %03x: an arithmetic start given as safe has no p3ok", umx12_bad, $time, i_fop);
    end
    if (rst_n && cmd_valid && cmd_ready && p3s_u9) umx9_cov = umx9_cov + 1;
    if (rst_n && cmd_valid && cmd_ready && p3s_u10) umx10_cov = umx10_cov + 1;
    if (rst_n && p3s_take && cmd_valid) umx11_cov = umx11_cov + 1;
    if (rst_n && p3e_new) umx12_cov = umx12_cov + 1;
    if (rst_n && spec_res && (state == S_OPW)) umx13_cov = umx13_cov + 1;
    if (rst_n && cmd_valid && cmd_ready && p3_res0_i && (c_cls == CLS_STORE)) umx14_cov = umx14_cov + 1;
end
final $display("[z486] umx9 coverage: %0d umx10 coverage: %0d umx11 coverage: %0d umx12 coverage: %0d umx13 coverage: %0d umx14 coverage: %0d",
               umx9_cov, umx10_cov, umx11_cov, umx12_cov, umx13_cov, umx14_cov);
// P2i Lab (umx3s): UMX3-STCHECK, a memory store started ahead of its check (i_spec) whose write-back,
// once the CPU let it go on (spec_go), stops it (an unmasked exception: abort, nothing stored; the
// CPU's store word would wait for ever). x87_unit gives spec_go only to a store that cannot stop:
// after its result (spec_stop 0), or before it when the instruction before can raise nothing and
// leaves a number in ST(0) (umx3s); a store that stops is dropped (spec_drop) before its write-back.
reg     umx3st_seen = 1'b0;
integer umx3st_bad = 0;
always @(posedge clk) begin
    umx3st_seen <= rst_n && i_spec && i_mem && (d_cls == CLS_STORE) && (state == S_STOUT) && abort;
    if (rst_n && i_spec && i_mem && (d_cls == CLS_STORE) && (state == S_STOUT) && abort && !umx3st_seen) begin
        umx3st_bad = umx3st_bad + 1;
        if (umx3st_bad <= 5)
            $display("UMX3-STCHECK %0d t=%0t fop %03x: a store let go on by the CPU stops (an unmasked exception, nothing stored)",
                     umx3st_bad, $time, i_fop);
    end
end
// synthesis translate_on

// R14-lite (P2i Lab): fpu_arith starts in the operand state itself, on the operands as that state
// reads them (ram_q, the converted m32 / m64 operand f_cv, the memory operand to convert), instead
// of a cycle later from st0 / opb: one cycle less for every instruction that runs fpu_arith from
// S_FCVT, S_CVT, S_RD0W (a converted memory operand, FTST, FSQRT, FRNDINT, FIST / FISTP / FBSTP)
// and S_RDIW. The conditions are those of the branches below that start fpu_arith (which then
// leave a_start clear); not FST m32 / m64 (their start depends on ram_q through st_x_ok).
// fpu_arith reads its inputs only in its start cycle. Simulation switches: +p2i_r14l_off, the
// start a cycle later as before; +p2i_r14l_break, a broken version for the checks (S_FCVT takes
// ST(0) from st0, which is written in that cycle)
reg r14l_off_sim = 1'b0;
reg r14l_break_sim = 1'b0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_r14l_off")) $fatal(1, "+p2i_r14l_off is gone (opsel, 23 December 2026)");
    if ($test$plusargs("p2i_r14l_break")) r14l_break_sim = 1'b1;
end
// synthesis translate_on
// P2i Lab (fistx): a FIST / FISTP m16 / m32 with PE masked does not start fpu_arith in S_RD0W
wire fistx_st  = fistx_on && st_int32 && cw[5] && !t_on;
wire st_i_ok   = fistx_st && st_i[34];
// (P2i Lab, fcomx: not a compare, done there or started a cycle later; fistx: the same for FIST)
wire e_fcvt    = (state == S_FCVT) && !(fden_r && f_cv[81]) && (d_cls != CLS_LOAD) &&         // (fmtr)
                 !empty[top] && !(fcomx_on && (d_cls == CLS_CMP));
wire e_cvt     = (state == S_CVT) && (d_mfmt != MF_BCD);
wire e_rd0w_ac = (state == S_RD0W) && ((d_cls == CLS_ARITH) || (d_cls == CLS_CMP)) && (i_mem || i_ftst) &&
                 !empty[top];
wire e_rd0w_st = (state == S_RD0W) && (d_cls == CLS_STORE) && i_mem && !empty[top] && !fistx_st &&
                 ((d_mfmt == MF_I16) || (d_mfmt == MF_I32) || (d_mfmt == MF_I64) || (d_mfmt == MF_BCD));
wire e_rd0w_un = (state == S_RD0W) && (d_cls == CLS_UNARY) && ((d_sub == 4'd3) || (d_sub == 4'd4)) &&
                 !empty[top];
wire e_rdiw    = (state == S_RDIW) && !((d_cls == CLS_LOAD) || (d_cls == CLS_XCH) || (d_cls == CLS_BINARY)) &&
                 !(e0 || empty[p_sti]);
`ifdef P2I_CORE_FAST
// R26 (rd2): a register arithmetic / compare form (ST(0) and ST(i) both valid) starts in S_RD0W, with
// ST(0) from ram_q and ST(i) from ram_q2; at Fast settings only (no 486 duration), with R14-lite
wire e_rd0w_rr = (state == S_RD0W) && !rd2_off_sim && !r14l_off_sim && (t_rate == 17'd0) && !t_on &&
                 ((d_cls == CLS_ARITH) || ((d_cls == CLS_CMP) && !fcomx_on)) && !i_mem && !i_ftst &&
                 !empty[top] && !empty[p_sti];
assign e_start = !r14l_off_sim && (e_fcvt || e_cvt || e_rd0w_ac || e_rd0w_st || e_rd0w_un || e_rdiw ||
                                   e_rd0w_rr);
`else
assign e_start = !r14l_off_sim && (e_fcvt || e_cvt || e_rd0w_ac || e_rd0w_st || e_rd0w_un || e_rdiw);
`endif
assign e_op    = e_cvt ? cvt_op : e_rd0w_st ? st_op : e_rd0w_un ? ((d_sub == 4'd3) ? A_SQRT : A_RNDINT) : ac_op;
assign e_pc    = (e_cvt || e_rd0w_st) ? 2'd3 : pcf;
assign e_keep  = e_cvt && (d_cls != CLS_LOAD);
// P2i Lab (R29): see fst_r32 above
`ifdef P2I_CORE_FAST
wire        st_r_ok = st_r[34] && !st_x[64] && (d_mfmt == MF_F32) && cw[5] && (t_rate == 17'd0) && !t_on &&
                      !r29_off_sim;
`else
wire        st_r_ok = 1'b0;
`endif
wire        st_xr_ok = st_x_ok || st_r_ok || st_i_ok;      // the image from S_RD0W: exact (fst_x) or rounded (R29, fistx)
assign      st_pre   = (state == S_RD0W) && (d_cls == CLS_STORE) && i_mem && (d_mfmt != MF_F80) && !empty[top] &&
                       st_xr_ok && !r21_off_sim;         // P2i Lab (st4): then S_STOUT (R21)
// synthesis translate_off
integer r29_n = 0, r29_inc = 0, r29_rc1 = 0, r29_rc2 = 0, r29_rc3 = 0, r29_wb = 0;
always @(posedge clk)
    if (rst_n && (state == S_RD0W) && (d_cls == CLS_STORE) && i_mem && !(empty[top] && !i_fstp1) && st_r_ok) begin
        r29_n = r29_n + 1;
        if (st_r[33]) r29_inc = r29_inc + 1;
        if (cw[11:10] == 2'd1) r29_rc1 = r29_rc1 + 1;
        if (cw[11:10] == 2'd2) r29_rc2 = r29_rc2 + 1;
        if (cw[11:10] == 2'd3) r29_rc3 = r29_rc3 + 1;
        if (i_spec && !spec_go) r29_wb = r29_wb + 1;
    end
final $display("[z486] r29 coverage: %0d m32 stores rounded in S_RD0W (%0d rounded up; RC down %0d, up %0d, chop %0d; %0d ahead of their check)",
               r29_n, r29_inc, r29_rc1, r29_rc2, r29_rc3, r29_wb);
// synthesis translate_on
assign e_dein  = e_rd0w_ac && i_mem && cvt_fl[1];
assign e_rev   = !(e_cvt || e_rd0w_st || e_rd0w_un) && d_rev;
// M3 (area, P2i Lab): both starts share two narrow multiplexers and one exchange (before M3 the
// start in the operand state had its own two, e_x0 and e_x1, and a_in and b_in each chose among
// five inputs). Simulation switch +p2i_m3_break, a broken version for the checks: ST(i) is not
// read in S_RDIW (the other side takes opb there)
reg m3_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_m3_break")) m3_break_sim = 1'b1;
// synthesis translate_on
// ST(0)'s side. A start in the operand state: the conversion input (a_zx, a_jx are clear from the
// command on), ST(0) read in this state (S_FCVT, S_RD0W) or before it (S_RDIW: st0). A start from
// the registers (a_start): the conversion input (a_cvt) or st0.
// P2i Lab (x0sel, timing only, 2026-12-17): fpu_arith reads the operands in a start's clock only. Of the two starts, the one
// from the registers (a_start) is a register itself and never comes with the other: the selects ask for it, and for the
// state and the form, instead of e_start, which also waits for the class and the stack's empty bits. In a clock without a
// start they give any value. Check "P2I X0SEL" (simulation: the former selects, in every start's clock);
// +p2i_x0sel_break=1, 2 (simulation only, broken versions for it): ST(i) of port 2 is not chosen; a conversion's
// second operand is opb.
reg  [1:0] x0sel_break_sim = 2'd0;
wire       e_rr_f = e_rr_r;                   // a register form (S_RD0W) (x87pre)
wire       e_rv_f = e_rv_r;                   // a reversed operation
// P2i Lab (opsel, space only, 2026-12-23): the selects by the state alone. A start from the registers comes in S_OPW (FST m32 / m64, FPREM,
// FSCALE, FXTRACT), S_CVTW (FBLD), S_XT2 (FXTRACT's exponent) or S_MCW (the microcode) and in no operand state; its operands are
// st0, or J (a_jx), and opb. An operation of one operand does not read the other one (fpu_arith: two_ops). An FBLD's opb and the converted
// form of a denormal go in exchanged. (Gone: +p2i_r14l_off, every start from the registers; +p2i_x0sel_break=2.)
wire         x0_q = ((state == S_FCVT) && !r14l_break_sim) || (state == S_RD0W);
wire         x0_c = (state == S_CVT) || a_jx;
// the other operand. In the operand state: the converted memory operand (S_FCVT), ST(i) (S_RDIW),
// 0 (conversion, FTST), opb (S_RD0W: the converted memory operand). From the registers: 0 (a_cvt)
// or opb.
// P2i Lab (busl, space only, 2026-12-23): bus_l, the bus of the other operand: memory's (converted; an m80 as it is), ST(i) from port 2 (R26)
// or opb. fpu_arith's second operand, the short compare (fcx_b) and the register file's write data (ram_wd, below) take it from here; each
// had a multiplexer of its own. A compare of an m32 / m64 that is left to fpu_arith starts in S_OPW, from obuf, which still holds it: opb no
// longer takes it. In a clock without a start it is any of them. Nothing that comes late may stand on it: fpu_sp24's result, and the quiet bit
// of a signaling NaN that FLD loads (wd_qt), go to ram_wd alone. Checks "P2I X0SEL", "P2I XBUS". +p2i_x87sp_break=18 (a broken version): that
// compare takes opb.
wire        bl_f  = (state == S_FCVT) || (state == S_CVT) || ((state == S_OPW) && d_cmp_r && (sp_brk != 6'd18));      // (fmtr)
// (fmtr: one gate a bit, behind the registers of the format; before, f_cv's choice between m32 and m64 stood in front of the m80's)
wire [79:0] f_ldm = { obuf[79:78], f80h_r ? obuf[77:64] : f64h_r ? { {4{fcv_md}}, obuf[77:68] } : { {7{fcv_md}}, obuf[77:71] },
                      f80h_r ? obuf[63] : !fcv_x0, f80h_r ? obuf[62:40] : f64h_r ? obuf[67:45] : obuf[70:48],
                      f80l_r ? obuf[39:0] : { obuf[44:16] & {29{f64l_r}}, 11'd0 } };
// synthesis translate_off
always @(posedge clk)
    if (rst_n && (f_ldm !== ((d_mfmt == MF_F80) ? obuf : { f_cv[79:63], (d_mfmt == MF_F64) ? obuf[67] : obuf[70], f_cv[61:0] })))
        $fatal(1, "P2I FMTR MISMATCH: the operand %h (format %0d) comes as %h", obuf, d_mfmt, f_ldm);
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire        bl_2  = (state == S_RD0W) && !i_mem && (x0sel_break_sim != 2'd1);
wire [79:0] bus_l = bl_2 ? ram_q2 : bl_f ? f_ldm : opb;
`else
wire [79:0] bus_l = bl_f ? f_ldm : opb;
`endif
// exchanged for a reversed operation, for FBLD (S_CVTW) and for the conversion of a denormal m32 / m64 (S_CVT: MF_F32, MF_F64)
assign x_rev = (state == S_CVT) ? !d_mfmt[2] : (e_rv_f || (state == S_CVTW));
// P2i Lab (opsel3, space only, 2026-12-23): each side chooses once among st0 (or a conversion's integer), ram_q and bus_l, with the exchange
// in its two selects (3: a zero); before, x0 and x1 chose among them and a_in and b_in between these two. An integer has zeros above it.
// Check "P2I X0SEL". +p2i_x87sp_break=29 (a broken version): FTST compares with bus_l.
function [79:0] x3; input [1:0] sh, s; input [79:0] v0, v1, v2;
    begin
        case (sh) 2'd0: x3[79:64] = v0[79:64]; 2'd1: x3[79:64] = v1[79:64]; 2'd2: x3[79:64] = v2[79:64]; default: x3[79:64] = 16'd0; endcase
        case (s)  2'd0: x3[63:0] = v0[63:0];   2'd1: x3[63:0] = v1[63:0];   2'd2: x3[63:0] = v2[63:0];   default: x3[63:0] = 64'd0;  endcase
    end
endfunction
// P2i Lab (cvtx, timing only, 2026-12-24): a conversion's integer does not come through here any more, in front of ST(0) on every operand's way:
// the first operand is 0 in a conversion, and the integer meets it in the last gate of fpu_arith's X (cv), where one input was free. It is 0
// in every clock but S_CVT's and a start's from the registers with J: the unit is idle there (X0SEL: a start never meets a working one).
// Checks "P2I CVTX", "P2I X0SEL" and "P2I X87REF". +p2i_cvtx_break=N (simulation only, broken versions for them): 1, the integer comes without its
// start's clock (J stands in X's gate while the unit works); 2, an m16's sign does not reach the upper half.
reg  [1:0]  cvtx_break_sim = 2'd0;
wire        cv_go = ((state == S_CVT) && d_mfmt[2]) || (a_jx && (a_start || (cvtx_break_sim == 2'd1)));
assign      cvt_x = { cvt_in[63:32] & {32{(cvtx_break_sim != 2'd2) || !fi16_r}}, cvt_in[31:0] } & {64{cv_go}};
wire [1:0]  x1_s  = ((state == S_RDIW) && !m3_break_sim) ? 2'd1 : (i_ftst && (sp_brk != 6'd29)) ? 2'd3 : 2'd2;
wire [1:0]  xa_s  = x_rev ? x1_s : { x0_c, x0_c || x0_q };
wire [1:0]  xb_s  = x_rev ? { x0_c, x0_c || x0_q } : x1_s;
assign a_in = x3(xa_s, xa_s, st0, ram_q, bus_l);
assign b_in = x3(xb_s, xb_s, st0, ram_q, bus_l);
// synthesis translate_off
initial if (!$value$plusargs("p2i_cvtx_break=%d", cvtx_break_sim)) cvtx_break_sim = 2'd0;
integer     cvtx_n = 0, cvtx_j = 0;
always @(posedge clk) if (rst_n) begin
    if ((cvt_x !== 64'd0) && (a_busy || (state == S_IDLE)))
        $fatal(1, "P2I CVTX MISMATCH: the integer %h stands before X in state %0d (busy %b)", cvt_x, state, a_busy);
    if ((e_start || a_start) && (a_op_in == A_FROMI)) begin
        cvtx_n = cvtx_n + 1;
        if (a_jx) cvtx_j = cvtx_j + 1;
    end
end
final $display("[fpu_core] cvtx coverage: %0d integers converted, %0d of them J or an exponent", cvtx_n, cvtx_j);
initial if (!$value$plusargs("p2i_x0sel_break=%d", x0sel_break_sim)) x0sel_break_sim = 2'd0;
always @(posedge clk)
    if (rst_n && i_spec && ((d_cls != CLS_STORE) || !i_mem) && ((state == S_OPW) || (state == S_WB)))
        $fatal(1, "P2I WBHOLD MISMATCH: class %0d waits for the CPU's go", d_cls);
wire [79:0] x0_ref = (e_start ? e_cvt : a_cvt) ? { 16'd0, cvt_ref } :
                     (e_start && (state != S_RDIW) && !(r14l_break_sim && (state == S_FCVT))) ? ram_q : st0;
`ifdef P2I_CORE_FAST
wire [79:0] x1_ref = !e_start ? (a_cvt ? 80'd0 : p2i_opb) :
                     (state == S_FCVT) ? p2i_fcv[79:0] : ((state == S_RDIW) && !m3_break_sim) ? ram_q :
                     e_rd0w_rr ? ram_q2 : (e_cvt || i_ftst) ? 80'd0 : p2i_opb;
`else
wire [79:0] x1_ref = !e_start ? (a_cvt ? 80'd0 : p2i_opb) :
                     (state == S_FCVT) ? p2i_fcv[79:0] : ((state == S_RDIW) && !m3_break_sim) ? ram_q :
                     (e_cvt || i_ftst) ? 80'd0 : p2i_opb;
`endif
wire       xr_ref = e_start ? e_rev : (a_rev && !a_cvt);
wire [4:0]  a_op_in  = a_start ? a_op : e_op;
wire [79:0] p2i_xr_a = xr_ref ? x1_ref : x0_ref;
wire [79:0] p2i_xr_b = xr_ref ? x0_ref : x1_ref;
// P2I X87REF (x87sp, 2026-12-23): the former arithmetic unit (fpu_arith_ref, at the end of fpu_arith.v: its text as it was) works beside the new
// one, on the operands as they went in before. In every clock: busy, done, the early result (with its value and flags) and p3ok; from a
// result's done to the next start: the value, put together for its memory format, and the flags; the quotient bits behind FPREM, FPREM1
// and FPTAN's and FSIN's reduction; FXTRACT's exponent. Not with the switches that take a shortcut away (the former unit has them all).
wire        p2i_xr_st = a_start || e_start;
wire        p2i_xr_busy, p2i_xr_done, p2i_xr_early, p2i_xr_p3, p2i_xr_p3n;
wire [79:0] p2i_xr_z, p2i_xr_zn;
wire [6:0]  p2i_xr_f, p2i_xr_fn;
wire [4:0]  p2i_xr_q;
wire [15:0] p2i_xr_x;
fpu_arith_ref u_arith_ref (
    .clk(clk), .rst_n(rst_n), .start(p2i_xr_st), .abort(sp_ab), .op((a_op_in == A_TOIU) ? A_TOI64 : a_op_in), .a(p2i_xr_a), .b(p2i_xr_b), .rc(a_rc),
    .pc(a_start ? a_pc : e_pc), .om(a_om), .um(a_um), .keep_snan(a_start ? a_keep : e_keep), .de_in(a_start ? a_dein : e_dein),
    .fast(t_rate == 17'd0), .kz_a(xr_ref ? p2i_xr_kb : p2i_xr_ka), .kz_b(xr_ref ? p2i_xr_ka : p2i_xr_kb), .fm(p2i_obuf[79:16]), .fm_f32(d_mfmt == MF_F32),
    .busy(p2i_xr_busy), .done(p2i_xr_done), .z(p2i_xr_z),
    .f_ie(p2i_xr_f[6]), .f_ze(p2i_xr_f[5]), .f_oe(p2i_xr_f[4]), .f_ue(p2i_xr_f[3]), .f_pe(p2i_xr_f[2]), .f_de(p2i_xr_f[1]), .f_c1(p2i_xr_f[0]),
    .f_q(p2i_xr_q), .zexp(p2i_xr_x), .early(p2i_xr_early), .z_n(p2i_xr_zn), .fl_n(p2i_xr_fn), .p3ok(p2i_xr_p3), .p3ok_now(p2i_xr_p3n)
);
function [1:0] p2i_xr_kz; input [47:0] m;
    p2i_xr_kz = (m == 48'd0) ? 2'd3 : (m[31:0] == 32'd0) ? 2'd2 : (m[15:0] == 16'd0) ? 2'd1 : 2'd0;
endfunction
wire [1:0]  p2i_xr_ka = p2i_xr_kz(x0_ref[47:0]), p2i_xr_kb = p2i_xr_kz(x1_ref[47:0]);
function [79:0] p2i_xr_pk; input [79:0] v; input [4:0] o;       // a result in its memory format
    p2i_xr_pk = (o == A_TOF32) ? { 48'd0, v[79], v[71:64], v[62:40] } : (o == A_TOF64) ? { 16'd0, v[79], v[74:64], v[62:11] } : v;
endfunction
function [79:0] p2i_xr_mg; input [79:0] v; input [4:0] o;       // (fbmag: FBSTP's integer without its sign)
    p2i_xr_mg = ((o == A_TOIU) && v[63]) ? { 16'd0, 64'd0 - v[63:0] } : v;
endfunction
reg  [4:0]  p2i_xr_op = 5'd0;
reg         p2i_xr_v = 1'b0, p2i_xr_vx = 1'b0, p2i_xr_off = 1'b0;
longint     p2i_xr_n = 0, p2i_xr_e = 0;
initial if ($test$plusargs("p2i_r11_off") || $test$plusargs("p2i_mul27_off") || $test$plusargs("p2i_setsh_off") || $test$plusargs("p2i_toi1_off") ||
            $test$plusargs("p2i_rnd1m_off") || $test$plusargs("p2i_mswap_off") || $test$plusargs("p2i_mul1_off") || $test$plusargs("p2i_mul1_nosw") ||
            $test$plusargs("p2i_prempd_off")) p2i_xr_off = 1'b1;
wire        p2i_xr_std = a_done_r || p2i_xr_v;
wire        p2i_xr_bad = ({ a_busy, a_done_r, a_early, a_p3ok } !== { p2i_xr_busy, p2i_xr_done, p2i_xr_early, p2i_xr_p3 }) ||
                         (p2i_xr_st && (a_p3ok_now !== p2i_xr_p3n)) ||
                         (a_early && ({ p2i_xr_pk(a_zn, p2i_xr_op), a_fln } !== { p2i_xr_zn, p2i_xr_fn })) ||
                         (p2i_xr_std && ({ p2i_xr_pk(a_z_r, p2i_xr_op), a_ie_r, a_ze_r, a_oe_r, a_ue_r, a_pe_r, a_de_r, a_c1_r } !== { p2i_xr_mg(p2i_xr_z, p2i_xr_op), p2i_xr_f })) ||
                         (p2i_xr_std && ((p2i_xr_op == A_PREM) || (p2i_xr_op == A_PREM1) || (p2i_xr_op == U_TRED)) && (a_q !== p2i_xr_q)) ||
                         (((a_done_r && (p2i_xr_op == A_XTRACT)) || p2i_xr_vx) && (a_zexp !== p2i_xr_x));
always @(posedge clk)
    if (!rst_n) begin
        p2i_xr_v  <= 1'b0;
        p2i_xr_vx <= 1'b0;
    end else if (!p2i_xr_off) begin
        if (p2i_xr_bad)
            $fatal(1, "P2I X87REF MISMATCH: operation %0d (busy done early p3ok %b, before %b): %h flags %b, before %h %b; early %h %b, before %h %b; Q %b (%b) exponent %h (%h)",
                   p2i_xr_op, { a_busy, a_done_r, a_early, a_p3ok }, { p2i_xr_busy, p2i_xr_done, p2i_xr_early, p2i_xr_p3 },
                   p2i_xr_pk(a_z_r, p2i_xr_op), { a_ie_r, a_ze_r, a_oe_r, a_ue_r, a_pe_r, a_de_r, a_c1_r }, p2i_xr_z, p2i_xr_f,
                   p2i_xr_pk(a_zn, p2i_xr_op), a_fln, p2i_xr_zn, p2i_xr_fn, a_q, p2i_xr_q, a_zexp, p2i_xr_x);
        if (p2i_xr_st) p2i_xr_op <= a_op_in;
        p2i_xr_v  <= !p2i_xr_st && !(sp_ab && a_busy) && p2i_xr_std;
        p2i_xr_vx <= !(p2i_xr_st && (a_op_in == A_XTRACT)) && ((a_done_r && (p2i_xr_op == A_XTRACT)) || p2i_xr_vx);
        if (a_done_r) p2i_xr_n <= p2i_xr_n + 1;
        if (a_early)  p2i_xr_e <= p2i_xr_e + 1;
    end
final if (p2i_xr_n != 0) $display("[fpu_core] x87ref coverage: results compared %0d, of them early %0d", p2i_xr_n, p2i_xr_e);
integer x0sel_e = 0, x0sel_a = 0, x0sel_r = 0;
always @(posedge clk)
    if (rst_n && (e_start || a_start)) begin
        if (e_start) x0sel_e = x0sel_e + 1; else x0sel_a = x0sel_a + 1;
        if (x_rev) x0sel_r = x0sel_r + 1;
        // (opsel, fromd: a conversion's input alone counts, of a denormal m32 / m64 its sign and its fraction at their places; the second
        // operand of an operation of one operand does not)
        if ((e_start && a_start) || a_busy ||
            ((cvt_x !== 64'd0) && (a_op_in != A_FROMI)) || ((a_op_in == A_FROMI) && (a_in !== 80'd0) && (state != S_CVTW)) ||            // (cvtx)
            ((e_start ? e_cvt : a_cvt) ? ((a_op_in == A_FROMI) ? ((a_in[63:0] | cvt_x) !== p2i_xr_a[63:0]) :
                                          ({ a_in[79], a_in[63:0] } !== ((a_op_in == A_FROMF32) ? { p2i_obuf[79], 1'b0, p2i_obuf[70:48], 40'd0 } :
                                                                                                  { p2i_obuf[79], 1'b0, p2i_obuf[67:16], 11'd0 }))) :
                                         ((a_in !== p2i_xr_a) ||
                                          (((a_op_in <= A_DIV) || (a_op_in == A_CMP) || (a_op_in == A_UCMP) ||
                                            ((a_op_in >= A_SCALE) && (a_op_in <= A_PREM1))) && (b_in !== p2i_xr_b)))))
            $fatal(1, "P2I X0SEL MISMATCH: state %0d starts %b%b busy %b operation %0d, operands %h (%h) %h (%h) exchanged %b (%b)",
                   state, e_start, a_start, a_busy, a_op_in, a_in, p2i_xr_a, b_in, p2i_xr_b, x_rev, xr_ref);
        if ((a_op_in >= A_FROMF32) && (a_op_in <= A_FROMF64) && !(e_start && f_cv[81]))
            $fatal(1, "P2I FROMD MISMATCH: fpu_arith converts an m32 / m64 operand that is no denormal: %h", obuf);
    end
final $display("[z486] x0sel coverage: %0d starts in the operand state, %0d from the registers, %0d exchanged",
               x0sel_e, x0sel_a, x0sel_r);
// synthesis translate_on
`ifdef P2I_CORE_FAST
// P2i Lab (ksel, the Fast core, 2026-12-16, timing): fpu_arith's start of a multiplication needs the number of
// zero 16-bit chunks at the low end of both significands (ms_kx, ms_ky). Found on x0 and x1, two 48-bit zero
// tests stood behind the forwards and the selects above and in front of the chunk's multiplexer. Here each
// source is counted by itself and the counts go through the same selects. A conversion is never a
// multiplication: its input is left out. (kz_fd: the count of fwd_d, registered with it.)
// +p2i_ksel_break (simulation, a broken version for fpu_arith's check): port 2's count is port 1's.
reg ksel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ksel_break")) ksel_break_sim = 1'b1;
// synthesis translate_on
function [1:0] kz;
    input [47:0] m;
    kz = (m == 48'd0) ? 2'd3 : (m[31:0] == 32'd0) ? 2'd2 : (m[15:0] == 16'd0) ? 2'd1 : 2'd0;
endfunction
wire [1:0] kz_wd  = kzc(wd_z[2:0]);                                   // (zshr; kz: for the checks)
reg  [1:0] kz_fd;
always @(posedge clk) kz_fd <= kz_wd;
wire [3:0] rd_z   = zc(ram_rd[63:0]);
wire [3:0] rd2_z  = zc(ram_rd2[63:0]);
wire [1:0] kz_q   = fwd2 ? kz_wd : fwd_hit ? kz_fd : kzc(rd_z[2:0]);
wire [1:0] kz_q2  = ksel_break_sim ? kz_q : fwd2b ? kz_wd : fwd_hit2 ? kz_fd : kzc(rd2_z[2:0]);
// P2i Lab (kzopb, timing only, 2026-12-17): opb's count is a register loaded with it, from its sources' counts (the register
// file's is there already, kz_q). Its 48-bit zero test stood in front of the operands' exchange and of the multiplier's first chunk.
// A result goes into opb in front of a multiplication only as a converted operand (S_CVTW), which is exact, so never an early one:
// the result's register is enough. No multiplication starts on an opb left by the digit steps (OP_BCDS, OP_SHL, OP_BYTE): they
// leave 0. Checks "P2I KZOPB MISMATCH" (here and behind opb's writes) and P2I KSEL (fpu_arith). +p2i_kzopb_break=N (simulation
// only, broken versions for them): 1, the register file's count is not taken; 2, the result's is not.
reg  [1:0] kz_opb_r;
reg  [1:0] kzopb_break_sim = 2'd0;
wire [1:0] kz_opb = kz_opb_r;
// synthesis translate_off
initial if (!$value$plusargs("p2i_kzopb_break=%d", kzopb_break_sim)) kzopb_break_sim = 2'd0;
wire p2i_kzo_x1 = a_start ? !a_cvt : !((state == S_FCVT) || (state == S_RDIW) || ((state == S_RD0W) && e_rr_f) || e_cvt || i_ftst);
always @(posedge clk)
    if (rst_n && (a_start || e_start) && p2i_kzo_x1 && ((a_start ? a_op : e_op) == A_MUL) && (kz_opb_r !== kz(opb[47:0])))
        $fatal(1, "P2I KZOPB MISMATCH: %0d zero chunks counted, state %0d, operand %h", kz_opb_r, state, opb);
// synthesis translate_on
wire [1:0] kz_x0  = x0_q ? kz_q : kzc(s0_z);                          // (zshr)
wire [2:0] kz_cvz = { fcv_is64 ? (fz_c && fz_d) : (obuf[55:48] == 8'd0), !fcv_is64 || fz_b, !fcv_is64 || fz_a };       // f_cv's
wire [1:0] kz_cv  = kzc(kz_cvz);
wire [1:0] kz_x1  = bl_f ? kz_cv : ((state == S_RDIW) && !m3_break_sim) ? kz_q :          // (opsel, busl: the operands' selects)
                    ((state == S_RD0W) && e_rr_f) ? kz_q2 : (i_ftst && (x87pre_break_sim != 2'd3)) ? 2'd3 : kz_opb;       // (x87pre: FTST)
assign     kz_a   = x_rev ? kz_x1 : kz_x0;
assign     kz_b   = x_rev ? kz_x0 : kz_x1;
// P2i Lab (mulop, timing only, 2026-12-24): the multiplier's own way to its first operands. No multiplication is exchanged by its code (there is no
// reversed FMUL), has a conversion's integer or FTST's zero: its first operand is port 1's word (S_FCVT, S_RD0W) or st0, the second one the
// bus (port 1's word in S_RDIW, where only +p2i_rd2_off starts one). The common selects (x3, x_rev) and the counts' (kzc, kz_x0, kz_x1, kz_a, kz_b) stood in front of the exchange
// of the two and of the first chunk. Now each source tells which of its chunks are zero, uncounted (fd_zr: fwd_d's, registered with it), has its
// chunk by these alone, and one gate compares two of them (fpu_arith: mo_gt, mo_a, mo_c, with the check).
reg  [2:0] fd_zr;
always @(posedge clk) fd_zr <= wd_z[2:0];
assign     mo_q   = x0_q;
assign     mo_r   = rd2_off_sim && (state == S_RDIW) && !m3_break_sim;    // (0 on the board: a register form starts in S_RD0W, or finds a stack fault)
assign     mo_p   = ram_q[63:0];
assign     mo_l   = bus_l[63:0];
assign     mo_zs  = s0_z;
assign     mo_zp  = fwd2 ? wd_z[2:0] : fwd_hit ? fd_zr : rd_z[2:0];
assign     mo_zl  = bl_2 ? (fwd2b ? wd_z[2:0] : fwd_hit2 ? fd_zr : rd2_z[2:0]) : bl_f ? kz_cvz : { &kz_opb, kz_opb[1], |kz_opb };
`else
assign     { mo_q, mo_r, mo_p, mo_l, mo_zs, mo_zp, mo_zl } = 139'd0;          // (mulop: the Fast core)
assign     rq_zero = rq_e0 && rq_h0 && !ram_q[63];                    // (zshr)
assign     sp_dn  = 1'b0;             // (sp24: the Fast core only)
assign     sp_z   = 40'd0;
assign     sp_pe  = 1'b0;
assign     sp_c1  = 1'b0;
assign     sp_ab  = 1'b0;
assign     kz_a   = 2'd0;             // (read at Fast only)
assign     kz_b   = 2'd0;
assign     fcx_go = 1'b0;             // (fcomx: the Fast core only)
assign     fcx_cc = 4'd0;
`endif
`ifdef P2I_CORE_FAST
// P2i Lab (p3e, the Fast core, 2026-12-15): p3_safe_e's operand test p3e_ok, equal to fpu_arith's p3ok_now in
// every e_start cycle, without its operand path. p3ok_now looks at the operands after the selects above (x0,
// x1, then a_in / b_in by x_rev), which wait for the start's state and the conversion's denormal check (e_fcvt):
// on kit z486m-fast55-s1 the 200 worst paths ran from obuf through those selects and p3ok_now's compares, then
// p3_safe_e, into acc_pre (top_c, rmap) and through x87_control's p3_quiet into x87_unit (its direct path's
// registers): -7.112 ns. Here the class of each operand source (p3c: a normal number of exponent field
// 3000h-4FFFh, a true zero) is found from the source itself, beside those selects, and the classes go through
// the same selects for the starts whose operation can be an add, subtract, multiply or divide: e_op is at most
// A_DIV only as ac_op of a class other than CLS_CMP, in the starts e_fcvt (ST(0), the converted m32 / m64
// operand), e_rd0w_ac (ST(0), opb), e_rdiw (st0, ST(i)) and e_rd0w_rr (ST(0), ST(i) from port 2). A conversion,
// a store, FSQRT, FRNDINT, a compare or FTST has e_op above A_DIV, so the class taken for it does not matter.
// P2I P3E-CHECK (simulation): p3e_ok and fpu_arith's p3ok_now differ in an e_start cycle, or p3_safe_e holds
// in a last state that takes a command (acc_pre takes p3_safe_as). +p2i_p3e_break=1 / 2 (simulation, broken versions
// for the check): the second operand's class of a register form started in S_RD0W is ST(0)'s / of a start in
// S_FCVT is opb's.
reg [1:0] p3e_break_sim = 2'd0;
reg       p3e_okbrk_sim = 1'b0;      // fpu_arith's +p2i_p3ok_break (its operands not looked at), read here too
// synthesis translate_off
integer   p3e_bv;
initial begin
    if ($value$plusargs("p2i_p3e_break=%d", p3e_bv)) p3e_break_sim = p3e_bv[1:0];
    if ($test$plusargs("p2i_p3ok_break")) p3e_okbrk_sim = 1'b1;
end
// synthesis translate_on
function [1:0] p3c;                  // { a normal number of exponent field 3000h-4FFFh, a true zero }
    input [79:0] v;
    p3c = { ((v[78:76] == 3'd3) || (v[78:76] == 3'd4)) && v[63], (v[78:64] == 15'd0) && (v[63:0] == 64'd0) };
endfunction
// P2i Lab (p3csrc, timing only, 2026-12-17): the class of a value read from the register file is found from each of its
// three sources (the write that lands, the last write, the RAM), as the zero chunks are (kz_q, kz_q2): the forward's
// compare of the slots (ram_wa through the map) stood in front of the whole test, and p3_safe_e behind it. The class of
// the last write is registered with it (p3c_fd). Check "P2I P3CSRC" (simulation).
// +p2i_p3csrc_break=N (simulation only, broken versions for the check): 1, port 1's last write has the class of the RAM's
// value; 2, port 2's write that lands.
reg  [1:0] p3csrc_break_sim = 2'd0;
// synthesis translate_off
integer    p3csrc_bv;
initial if ($value$plusargs("p2i_p3csrc_break=%d", p3csrc_bv)) p3csrc_break_sim = p3csrc_bv[1:0];
// synthesis translate_on
reg  [1:0] p3c_fd;
always @(posedge clk) p3c_fd <= p3c_wd;
wire [1:0] p3c_rd    = { p3n(ram_rd), (ram_rd[78:64] == 15'd0) && (&rd_z) };          // (zshr)
wire [1:0] p3c_rd2   = { p3n(ram_rd2), (ram_rd2[78:64] == 15'd0) && (&rd2_z) };
wire [1:0] p3c_ramq  = fwd2 ? p3c_wd : (fwd_hit && (p3csrc_break_sim != 2'd1)) ? p3c_fd : p3c_rd;
wire [1:0] p3c_ramq2 = (fwd2b && (p3csrc_break_sim != 2'd2)) ? p3c_wd : fwd_hit2 ? p3c_fd : p3c_rd2;
assign     rq_zero   = p3c_ramq[0];                                                    // (zshr)
// synthesis translate_off
integer p3csrc_f2 = 0, p3csrc_f1 = 0, p3csrc_b2 = 0, p3csrc_b1 = 0;
always @(posedge clk)
    if (rst_n) begin
        if ((p3c_ramq !== p3c(ram_q)) || (p3c_ramq2 !== p3c(ram_q2)))
            $fatal(1, "P2I P3CSRC MISMATCH: port 1 class %b, its value's %b; port 2 class %b, its value's %b (state %0d)",
                   p3c_ramq, p3c(ram_q), p3c_ramq2, p3c(ram_q2), state);
        if (e_start && fwd2)               p3csrc_f2 = p3csrc_f2 + 1;
        if (e_start && !fwd2 && fwd_hit)   p3csrc_f1 = p3csrc_f1 + 1;
        if (e_start && fwd2b)              p3csrc_b2 = p3csrc_b2 + 1;
        if (e_start && !fwd2b && fwd_hit2) p3csrc_b1 = p3csrc_b1 + 1;
    end
final $display("[z486] p3csrc coverage: starts with port 1 from the landing write %0d, the last write %0d, port 2 %0d and %0d",
               p3csrc_f2, p3csrc_f1, p3csrc_b2, p3csrc_b1);
// synthesis translate_on
wire [1:0] p3c_st0   = { p3n(st0), s0_e0 && s0_ze };                                   // (zshr)
// synthesis translate_off
always @(posedge clk) if (rst_n) begin
    if ({ kz_wd, p3c_wd, u14_pl } !== { kz(ram_wd[47:0]), p3c(ram_wd), tag_of(ram_wd, 1'b0) != 2'b10 })
        $fatal(1, "P2I ZSHR MISMATCH: %h written: count %0d class %b plain %b", ram_wd, kz_wd, p3c_wd, u14_pl);
    if ({ kzc(rd_z[2:0]), p3c_rd, kzc(rd2_z[2:0]), p3c_rd2 } !== { kz(ram_rd[47:0]), p3c(ram_rd), kz(ram_rd2[47:0]), p3c(ram_rd2) })
        $fatal(1, "P2I ZSHR MISMATCH: read %h (%b %b) and %h (%b %b)", ram_rd, rd_z, p3c_rd, ram_rd2, rd2_z, p3c_rd2);
    if ({ kzc(s0_z), p3c_st0, kz_cv } !== { kz(st0[47:0]), p3c(st0), kz(f_cv[47:0]) })
        $fatal(1, "P2I ZSHR MISMATCH: ST(0) %h: %b %b, a converted operand %h: %0d", st0, s0_z, p3c_st0, f_cv, kz_cv);
end
// synthesis translate_on
// P2i Lab (fcvcls, timing only, 2026-12-17): the converted m32 / m64 operand's class from the operand as memory gives it: zero when all its
// bits but the sign are, else a plain number unless its exponent is all ones (the converted exponent is then in 3C00h-43FEh).
// It was tested on the converted form, behind the conversion. Check "P2I FCVCLS". +p2i_fcvcls_break=N (simulation only, broken
// versions for it): 1, an m64's low half is not looked at; 2, an infinity and a NaN are plain numbers.
reg  [1:0] fcvcls_break_sim = 2'd0;
// synthesis translate_off
integer    fcvcls_bv;
initial if ($value$plusargs("p2i_fcvcls_break=%d", fcvcls_bv)) fcvcls_break_sim = fcvcls_bv[1:0];
// synthesis translate_on
// (zshr: fcv_h0, fcv_l0, fcv_ni32, fcv_ni64: with the conversion, above)
wire       fcv_zc   = fcv_h0 && (!fcv_is64 || fcv_l0 || (fcvcls_break_sim == 2'd1));
wire [1:0] p3c_fcv  = { !(fcv_ni && (fcvcls_break_sim != 2'd2)) && !fcv_zc, fcv_zc };
// synthesis translate_off
wire [1:0] p2i_fcvc_ref = p3c({ f_cv[79:64], f_cv[63] || f_cv[81], f_cv[62:0] });      // (fromd: a denormal counts as before)
always @(posedge clk)
    if (rst_n && (state == S_FCVT) && (p3c_fcv !== p2i_fcvc_ref))
        $fatal(1, "P2I FCVCLS MISMATCH: class %b, of the converted operand %b (%020h, m64 %b)", p3c_fcv, p2i_fcvc_ref, obuf, fcv_is64);
// synthesis translate_on
wire [1:0] p3c_opb   = p3c(opb);
// P2i Lab (fcomx): the compare of two plain numbers, ST(0) with the converted m32 / m64 operand (S_FCVT) or ST(i) from port 2
// (S_RD0W): by sign, then by { exponent, significand } (both have their integer bit, or are zero)
// P2i Lab (cmpsrc, timing only, the Fast core, 2026-12-24): THE SHORT COMPARE'S OTHER OPERAND. It was the common bus (bus_l), which chooses by the state (S_CVT and S_OPW too,
// for fpu_arith) between memory's form, ST(i) and opb: a gate with 31 readers, then two more a bit, in front of the compare's six. This compare, and the test
// of the low bits for the short unit, are for an m32 or m64 in S_FCVT, and for ST(i) in S_RD0W with no memory operand: known with the command, one gate a bit.
// Check "P2I CMPSRC": the bus, in those two states. +p2i_cmpsrc_break=N (simulation only, broken versions for it): 1, the low half is always ST(i)'s; 2, an
// m64's exponent is taken as an m32's.
`ifdef P2I_CORE_FAST
wire        cs_64    = f64h_r && (cmpsrc_break_sim != 2'd2);
wire [79:0] cs_m     = { obuf[79:78], cs_64 ? { {4{fcv_md}}, obuf[77:68] } : { {7{fcv_md}}, obuf[77:71] }, !fcv_x0, f64h_r ? obuf[67:45] : obuf[70:48],
                         obuf[44:16] & {29{f64l_r}}, 11'd0 };
wire [79:0] fcx_b    = { cmem_h_r ? cs_m[79:40] : ram_q2[79:40], cmem_l_r ? cs_m[39:0] : ram_q2[39:0] };
// synthesis translate_off
integer     p2i_cs_m = 0, p2i_cs_r = 0;
always @(posedge clk) if (rst_n && (x0sel_break_sim != 2'd1) && ((d_cls == CLS_CMP) || (d_cls == CLS_ARITH)) &&
                          ((state == S_FCVT) || ((state == S_RD0W) && !i_mem))) begin
    if (fcx_b !== bus_l) $fatal(1, "P2I CMPSRC MISMATCH: the other operand is %h, before %h (memory %b%b, format %0d, state %0d)", fcx_b, bus_l, cmem_h_r, cmem_l_r,
                                d_mfmt, state);
    if (d_cls == CLS_CMP) begin if (state == S_FCVT) p2i_cs_m <= p2i_cs_m + 1; else p2i_cs_r <= p2i_cs_r + 1; end
end
final if ((p2i_cs_m + p2i_cs_r) != 0) $display("[fpu_core] cmpsrc coverage: compares with a float of memory %0d, with a register %0d", p2i_cs_m, p2i_cs_r);
// synthesis translate_on
`else
wire [79:0] fcx_b    = bus_l;                                    // (busl; no short compare here)
`endif
wire [1:0]  fcx_bc   = (state == S_FCVT) ? p3c_fcv : p3c_ramq2;
wire        fcx_lt_m = ram_q[78:0] < fcx_b[78:0];
wire        fcx_eq_m = ram_q[78:0] == fcx_b[78:0];
wire        fcx_eq   = fcx_eq_m && ((ram_q[79] == fcx_b[79]) || p3c_ramq[0]);
wire        fcx_lt   = !fcx_eq && ((ram_q[79] != fcx_b[79]) ? ram_q[79] :
                                   (ram_q[79] && !fcomx_break_sim) ? (!fcx_lt_m && !fcx_eq_m) : fcx_lt_m);
assign      fcx_go   = fcomx_on && !t_on && (d_cls == CLS_CMP) && !empty[top] &&
                       (p3c_ramq != 2'd0) && (fcx_bc != 2'd0) &&
                       (((state == S_FCVT) && !f_cv[81]) ||
                        ((state == S_RD0W) && !i_mem && !i_ftst && !empty[p_sti]));
assign      fcx_cc   = { fcx_eq, 1'b0, 1'b0, fcx_lt };                 // C3 C2 C1 C0
// x0 and x1 at e_start for those starts (the selects above), then a_in and b_in (e_rev)
wire [1:0] p3e_c0 = ((state == S_RDIW) || (r14l_break_sim && (state == S_FCVT))) ? p3c_st0 : p3c_ramq;
wire [1:0] p3e_c1 = (state == S_FCVT) ? ((p3e_break_sim == 2'd2) ? p3c_opb : p3c_fcv) :
                    ((state == S_RDIW) && !m3_break_sim) ? p3c_ramq :
                    e_rd0w_rr ? ((p3e_break_sim == 2'd1) ? p3c_ramq : p3c_ramq2) : p3c_opb;
wire [1:0] p3e_ca = e_rev ? p3e_c1 : p3e_c0;
wire [1:0] p3e_cb = e_rev ? p3e_c0 : p3e_c1;
wire       p3e_old = (e_op <= A_DIV) && !e_dein && (p3e_ca[1] || p3e_ca[0] || p3e_okbrk_sim) &&
                    (p3e_cb[1] || (p3e_cb[0] && (e_op != A_DIV)) || p3e_okbrk_sim);
// P2i Lab (sfok, timing only, the Fast core, 2026-12-24): THE TWO OPERANDS OF A START ARE PLAIN OR ZERO. The class of the register file's word (a zero test of 79 bits
// behind the memory) went through its forwards, the operand's place, the operation's order and the test, two bits wide: nine gates in front of the CPU's issue.
// Exactly one operand of every start is port 1's word (ST(0), or ST(i) in S_RDIW), and only a divisor may not be a zero: whether port 1's word will do is
// told at each of its three sources (sf_q), beside the same for the other operand (sf_o), and the two meet in one gate. Check "P2I SFOK": the former test, in
// every clock. +p2i_sfok_break=N (simulation only, broken versions for it): 1, a divisor may be a zero; 2, a write that lands now is not seen on port 1.
// (the former way stays for the older broken versions, p3e_brk; it is 0 on the board)
reg  [1:0] sfok_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sfok_break=%d", sfok_break_sim)) sfok_break_sim = 2'd0;
// synthesis translate_on
wire       p3e_brk = (p3e_break_sim != 2'd0) || p3e_okbrk_sim || m3_break_sim || r14l_break_sim;
wire       sf_div  = (e_op == A_DIV) && (sfok_break_sim != 2'd1);
wire       sf_z0   = !(e_rev && sf_div);                                               // ST(0) (or the word read before) may be a zero
wire       sf_z1   = e_rev || !sf_div;                                                 // the other operand may
wire       sf_zq   = (state == S_RDIW) ? sf_z1 : sf_z0;
(* keep *) wire sf_q = (fwd2 && (sfok_break_sim != 2'd2)) ? (p3c_wd[1] || (p3c_wd[0] && sf_zq)) :
                       fwd_hit ? (p3c_fd[1] || (p3c_fd[0] && sf_zq)) : (p3c_rd[1] || (p3c_rd[0] && sf_zq));
wire       sf_q2   = fwd2b ? (p3c_wd[1] || (p3c_wd[0] && sf_z1)) : fwd_hit2 ? (p3c_fd[1] || (p3c_fd[0] && sf_z1)) : (p3c_rd2[1] || (p3c_rd2[0] && sf_z1));
(* keep *) wire sf_o = (e_op <= A_DIV) && !e_dein &&
                       ((state == S_RDIW) ? (p3c_st0[1] || (p3c_st0[0] && sf_z0)) : (state == S_FCVT) ? (p3c_fcv[1] || (p3c_fcv[0] && sf_z1)) :
                        e_rd0w_rr ? sf_q2 : (p3c_opb[1] || (p3c_opb[0] && sf_z1)));
assign     p3e_ok = p3e_brk ? p3e_old : (sf_q && sf_o);
// synthesis translate_off
integer    p2i_sf_n = 0, p2i_sf_d = 0, p2i_sf_z = 0;
always @(posedge clk) if (rst_n && !p3e_brk && (p3csrc_break_sim == 2'd0)) begin
    if ((sf_q && sf_o) !== p3e_old)
        $fatal(1, "P2I SFOK MISMATCH: state %0d class %0d operation %0d rev %b: the operands will do %b (%b %b), before %b (classes %b %b)", state, d_cls,
               e_op, e_rev, sf_q && sf_o, sf_q, sf_o, p3e_old, p3e_c0, p3e_c1);
    if (e_start && (e_op <= A_DIV)) begin
        if (p3e_old) p2i_sf_n <= p2i_sf_n + 1;
        if (e_op == A_DIV) p2i_sf_d <= p2i_sf_d + 1;
        if ((e_op == A_DIV) && p3e_cb[0]) p2i_sf_z <= p2i_sf_z + 1;
    end
end
final if (p2i_sf_n != 0) $display("[fpu_core] sfok coverage: starts whose operands will do %0d; divisions %0d, by a zero %0d", p2i_sf_n, p2i_sf_d, p2i_sf_z);
// synthesis translate_on
// P2i Lab (sp24, the Fast core, 2026-12-16): the arithmetic on numbers of at most 24 bits at 24-bit precision, with an
// m32 / m64 operand (S_FCVT) or between registers (S_RD0W), goes to fpu_sp24 (fpu_arith.v): the FPU is busy 2 cycles with
// an add, a subtract or a multiply (4 to 6 before) and 6 with a divide (16). Both operands are zeros or normal numbers of
// exponent field 3000h-4FFFh (p3e_ok), their 40 low bits zero. fpu_arith starts as for the others and drops the
// operation in the next cycle (sp_ab): this choice stays off its operands' registers. t_rate 0 only.
// P2I SP24-CHECK (simulation): a result differs from the exact one, or comes outside S_OPW. +p2i_sp24_off (simulation):
// as before; +p2i_sp24_ops=N: some of them only (1 add and subtract, 2 multiply, 4 divide); +p2i_sp24_break=N (broken
// versions for the checks): 1 the sticky bit of an alignment lost, 2 of a product, 3 a quotient one unit too high kept,
// 4 the exponent of a difference that lost two bits one too high, 5 RC not looked at, 6 the operation not dropped by
// fpu_arith, 7 the low bits of ST(0) not looked at
reg  [2:0] sp24_ops_sim = 3'd7;
reg  [2:0] sp24_brk_sim = 3'd0;
// synthesis translate_off
integer    sp24_v;
initial begin
    if ($test$plusargs("p2i_sp24_off")) sp24_ops_sim = 3'd0;
    if ($value$plusargs("p2i_sp24_ops=%d", sp24_v)) sp24_ops_sim = sp24_v[2:0];
    if ($value$plusargs("p2i_sp24_break=%d", sp24_v)) sp24_brk_sim = sp24_v[2:0];
end
// synthesis translate_on
wire [1:0] sp_op = arith_op[1:0];
wire       sp_go = (e_fcvt || e_rd0w_rr) && !r14l_off_sim && (d_cls == CLS_ARITH) && (t_rate == 17'd0) && !t_on &&
                   (pcf == 2'd0) && p3e_ok && ((ram_q[39:0] == 40'd0) || (sp24_brk_sim == 3'd7)) && (fcx_b[39:0] == 40'd0) &&
                   (sp_op[1] ? (sp_op[0] ? sp24_ops_sim[2] : sp24_ops_sim[1]) : sp24_ops_sim[0]);
reg        sp_ab_r;
always @(posedge clk) sp_ab_r <= rst_n && sp_go && (sp24_brk_sim != 3'd6);
assign     sp_ab = sp_ab_r;
// P2i Lab (fcvx, timing only, 2026-12-20): its second operand straight from memory's form, without the tests: the unit starts for plain
// numbers and zeros only, and a zero, whose exponent field is then not 0, is told apart (bz): it is never the larger one.
// +p2i_fcvx_break (simulation only, a broken version for P2I SP24-CHECK): it is not told
reg         fcvx_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fcvx_break")) fcvx_break_sim = 1'b1;
// synthesis translate_on
wire        sp_fcv = (state == S_FCVT);
wire [39:0] sp_bm  = { obuf[79:78], f64s_r ? { {4{!obuf[78]}}, obuf[77:68] } : { {7{!obuf[78]}}, obuf[77:71] }, !fcv_zero,
                       f64s_r ? obuf[67:45] : obuf[70:48] };                                // (fmtr)
wire [39:0] sp_b   = sp_fcv ? sp_bm : ram_q2[79:40];
fpu_sp24 u_sp24 (
    .clk(clk), .rst_n(rst_n), .en((state == S_FCVT) || (state == S_RD0W)), .go(sp_go), .run(state == S_OPW),
    .op(sp_op), .rev(d_rev), .a(ram_q[79:40]), .b(sp_b), .bz(sp_fcv && fcv_zero && !fcvx_break_sim), .rc(rcf), .brk(sp24_brk_sim),
    .done(sp_dn), .z(sp_z), .pe(sp_pe), .c1(sp_c1)
);
// synthesis translate_off
// the exact result: { PE, C1, value } of a op b (fpu_arith's order of the operands)
function [81:0] sp_ref; input [1:0] op; input [79:0] a; input [79:0] b; input [1:0] rc;
    reg         sa, sb, s, g, st, up;
    integer     d, e, i;
    reg [199:0] wl, ws, w, r;
    begin
        sa = a[79]; sb = b[79] ^ (op == 2'd1); w = 200'd0; e = 0; s = 1'b0;
        if (op == 2'd2) begin
            s = a[79] ^ b[79]; e = a[78:64] + b[78:64] - 16382;
            w[191:64] = { 64'd0, a[63:0] } * { 64'd0, b[63:0] };
        end else if (op == 2'd3) begin
            s = a[79] ^ b[79]; e = a[78:64] - b[78:64] + 16383;
            wl = { 73'd0, a[63:0], 63'd0 } << 64; ws = { 136'd0, b[63:0] };
            if (b[63:0] != 64'd0) begin w = wl / ws; w = (w << 64) | { 199'd0, ((wl % ws) != 200'd0) }; end
        end else begin
            wl = 200'd0; ws = 200'd0;
            if (a[78:64] >= b[78:64]) begin
                s = sa; e = a[78:64]; d = a[78:64] - b[78:64]; wl[191:128] = a[63:0]; ws[191:128] = b[63:0];
            end else begin
                s = sb; e = b[78:64]; d = b[78:64] - a[78:64]; wl[191:128] = b[63:0]; ws[191:128] = a[63:0];
            end
            if (ws != 200'd0) ws = (d > 120) ? 200'd1 : (ws >> d);
            if (sa == sb) w = wl + ws;
            else if (wl >= ws) w = wl - ws;
            else begin w = ws - wl; s = !s; end
            if ((w == 200'd0) && (sa != sb)) s = (rc == 2'd1);
        end
        if (w == 200'd0) sp_ref = { 2'b00, s, 79'd0 };
        else begin
            if (w[192]) begin w = { 1'b0, w[199:2], w[1] | w[0] }; e = e + 1; end
            for (i = 0; (i < 192) && !w[191]; i = i + 1) begin w = w << 1; e = e - 1; end
            g  = w[167]; st = (w[166:0] != 167'd0);
            up = (rc == 2'd0) ? (g && (st || w[168])) : (rc == 2'd1) ? (s && (g || st)) : (rc == 2'd2) ? (!s && (g || st)) : 1'b0;
            r  = w >> 168; if (up) r = r + 200'd1;
            r  = r << 40;  if (r[64]) begin r = r >> 1; e = e + 1; end
            sp_ref = { g || st, up, s, e[14:0], r[63:0] };
        end
    end
endfunction
integer     sp_n0 = 0, sp_n2 = 0, sp_n3 = 0, sp_bad = 0, sp_res = 0;
reg  [81:0] sp_x;
always @(posedge clk) if (rst_n) begin
    if (sp_go) begin
        sp_x <= sp_ref(sp_op, a_in, b_in, rcf);
        if (!sp_op[1]) sp_n0 = sp_n0 + 1; else if (!sp_op[0]) sp_n2 = sp_n2 + 1; else sp_n3 = sp_n3 + 1;
    end
    if (sp_dn) begin
        sp_res = sp_res + 1;
        if ((state != S_OPW) || ({ sp_pe, sp_c1, sp_z, 40'd0 } !== sp_x)) begin
            sp_bad = sp_bad + 1;
            if (sp_bad <= 5)
                $display("P2I SP24-CHECK %0d t=%0t state %0d op %0d: PE %b C1 %b %h, the exact result PE %b C1 %b %h",
                         sp_bad, $time, state, sp_op, sp_pe, sp_c1, { sp_z, 40'd0 }, sp_x[81], sp_x[80], sp_x[79:0]);
        end
    end
end
final $display("[z486] sp24 coverage: %0d adds and subtracts, %0d multiplies, %0d divides; %0d results, %0d wrong",
               sp_n0, sp_n2, sp_n3, sp_res, sp_bad);
// synthesis translate_on
// synthesis translate_off
integer p3e_bad = 0, p3e_n = 0, p3e_t = 0, p3e_acc = 0;
always @(posedge clk) begin
    if (rst_n && e_start) begin
        p3e_n = p3e_n + 1;
        if (p3e_ok) p3e_t = p3e_t + 1;
        if (p3e_ok !== a_p3ok_now) begin
            p3e_bad = p3e_bad + 1;
            if (p3e_bad <= 5)
                $display("P2I P3E-CHECK %0d t=%0t: state %0d class %0d op %0d rev %b: p3e_ok %b, p3ok_now %b",
                         p3e_bad, $time, state, d_cls, e_op, e_rev, p3e_ok, a_p3ok_now);
        end
    end
    if (rst_n && p3_safe_e && (acc_wb || acc_fin || acc_fcvt)) begin
        p3e_acc = p3e_acc + 1;
        if (p3e_acc <= 5)
            $display("P2I P3E-CHECK t=%0t: p3_safe_e in a last state (acc_wb %b acc_fin %b acc_fcvt %b)",
                     $time, acc_wb, acc_fin, acc_fcvt);
    end
end
final $display("[z486] p3e coverage: starts in the operand state %0d, p3e_ok %0d, mismatches %0d, in a last state %0d",
               p3e_n, p3e_t, p3e_bad, p3e_acc);
// synthesis translate_on
`endif
// synthesis translate_off
// checks: a start meets fpu_arith idle, and an early start goes on to the state that waits for it
reg e_prev = 1'b0;
always @(posedge clk) begin
    e_prev <= e_start && rst_n;
    if (rst_n && (a_start || e_start) && a_busy)
        $display("R14L-BUSY t=%0t state=%0d a_start=%0d e_start=%0d", $time, state, a_start, e_start);
    if (rst_n && e_prev && !((state == S_OPW) || (state == S_CVTW)))
        $display("R14L-MISMATCH t=%0t state=%0d", $time, state);
end
// synthesis translate_on
// R26 (P2i Lab, simulation check): ST(i) from port 2 in S_RD0W is the value that port 1 reads for it in
// S_RD0W (ram_ra = ST(i) there, as before R26), seen in the next cycle, S_OPW (no take in S_RD0W: no
// fwd2 there). A line RD2-CHECK otherwise.
`ifdef P2I_CORE_FAST
// synthesis translate_off
reg        rd2_chk = 1'b0;
reg [79:0] rd2_q;
always @(posedge clk) begin
    rd2_chk <= rst_n && e_rd0w_rr;
    rd2_q   <= ram_q2;
    if (rst_n && rd2_chk && (ram_q != rd2_q))
        $display("RD2-CHECK t=%0t: port 2 %h, port 1 %h", $time, rd2_q, ram_q);
end
// synthesis translate_on
`endif

// register file read address, by state
always @(*) begin
    case (state)
    // (P2i Lab, regmv: a last state there, the top after it)
    S_RD0W:  ram_ra = (rmv_ld || rmv_st) ? top_c : i_ftst ? top : (d_cls == CLS_BINARY) ? p_st1 : p_sti;
    S_TAGS:  ram_ra = tcount[2:0];
    S_EOUT:  ram_ra = { 5'd0, p_er };
    S_MCD:   ram_ra = u_pa;
    S_MCA:   ram_ra = u_pb;
    S_MCE:   ram_ra = 8'd15;                // T7
    S_MCE2:  ram_ra = 8'd14;                // T6
    // (R19: in a last state where a command can be taken, the top after it)
    default: ram_ra = (r19_break_sim == 3'd4) ? top : top_c;
    endcase
end

// P2i Lab (wbnum): the number of the register that this state writes, if it writes one (ram_wa, below: 8 to 15, a temporary of the microcode)
wire       wa_t = (state == S_MCX) || (state == S_MCW);
wire       wa_0 = (state == S_XT2) || (state == S_MCE2) ||
                  (((state == S_OPW) || (state == S_WB)) && ((d_cls == CLS_BINARY) || (d_cls == CLS_UNARY) || (d_cls == CLS_XCH)));
wire       wa_1 = (state == S_MCE2) ? (uw[1:0] == 2'd1) : ((d_cls == CLS_BINARY) && fault && (d_sub >= 4'd3));
reg  [2:0] wa_n;
always @(*)
    if (wa_t)                                          wa_n = u_d[2:0];
    else if (wa_0)                                     wa_n = wa_1 ? p_st1 : top;
    else if (state == S_EIN)                           wa_n = p_er;
    else if ((state == S_MCE3) || (state == S_XT3))    wa_n = p_m1;
    else                                               wa_n = lw_dst;          // a load, an arithmetic instruction, a store, S_XCH2
integer em_k;
// a store's pop, in the clock in which its last unit leaves (S_STOUT: nothing is left, or the CPU takes the last one; not at a cancel)
wire       pop_c = (state == S_STOUT) && !abort && (d_cls == CLS_STORE) && (d_pops != 2'd0) && (sp_brk != 6'd30);
(* keep *) wire pop_s = pop_c && (!x_more || (x_last && st_ack && !xfer_cancel_st));                            // (poplim)
// synthesis translate_off
reg  [2:0] p2i_tp;
reg  [7:0] p2i_em, p2i_wa;
reg        p2i_tv = 1'b0;
integer    p2i_tn = 0;
always @(posedge clk) begin
    p2i_tv <= rst_n;
    if (rst_n && p2i_tv && ((top !== p2i_tp) || (empty !== p2i_em) || (ram_we && (ram_wa !== p2i_wa))))
        $fatal(1, "P2I WBNUM MISMATCH: top %0d (%0d) empty %b (%b) register written %b %02x (%02x)", top, p2i_tp, empty, p2i_em, ram_we, ram_wa, p2i_wa);
    if (rst_n && ram_we) p2i_tn <= p2i_tn + 1;
end
final if (p2i_tn != 0) $display("[fpu_core] wbnum coverage: %0d registers written", p2i_tn);
// synthesis translate_on
// P2i Lab (sthold, in the machine below): +p2i_sthold_break=N (simulation only, broken versions for the check): the cancel is not looked at in 1, S_LDIN; 2, the
// S_WB of a store that waits for its go; 3, S_STOUT.
reg  [1:0] sthold_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sthold_break=%d", sthold_break_sim)) sthold_break_sim = 2'd0;
reg        p2i_sx_v = 1'b0;
reg  [4:0] p2i_sx_r, p2i_sx_s;
integer    p2i_sx_n = 0, p2i_sx_l = 0, p2i_sx_w = 0, p2i_sx_o = 0;
always @(posedge clk) begin
    p2i_sx_v <= rst_n && ((state == S_LDIN) || (state == S_STOUT) || ((state == S_WB) && (d_cls == CLS_STORE) && i_mem && i_spec && !spec_go));
    p2i_sx_s <= state;
    p2i_sx_r <= (state == S_LDIN)  ? (xfer_cancel ? S_IDLE : !(ld_take && x_last) ? S_LDIN : (d_cls == CLS_CTRL) ? S_FIN :
                                      (d_mfmt == MF_F32 || d_mfmt == MF_F64 || d_mfmt == MF_F80) ? S_FCVT : S_CVT) :
                (state == S_STOUT) ? ((xfer_cancel && x_more) ? S_IDLE : (!x_more || (st_ack && x_last)) ? s_fin : S_STOUT) :
                                     (xfer_cancel ? S_IDLE : S_WB);
    if (rst_n && p2i_sx_v) begin
        p2i_sx_n <= p2i_sx_n + 1;
        if (state !== p2i_sx_r) $fatal(1, "P2I STHOLD MISMATCH: from state %0d to %0d, before to %0d", p2i_sx_s, state, p2i_sx_r);
    end
    if (rst_n && (state == S_STOUT) && x_more && (xfer_cancel !== xfer_cancel_st))
        $fatal(1, "P2I POPLIM MISMATCH: a store whose units leave is cancelled %b, without the segment's limit check %b", xfer_cancel, xfer_cancel_st);
    if (rst_n && xfer_cancel) begin
        if (state == S_LDIN)             p2i_sx_l <= p2i_sx_l + 1;
        if ((state == S_WB) && (d_cls == CLS_STORE) && i_mem && i_spec && !spec_go) p2i_sx_w <= p2i_sx_w + 1;
        if ((state == S_STOUT) && x_more) p2i_sx_o <= p2i_sx_o + 1;
    end
end
final if (p2i_sx_n != 0) $display("[fpu_core] sthold coverage: %0d clocks of a transfer; cancelled in S_LDIN %0d, in a waiting store's S_WB %0d, in S_STOUT %0d", p2i_sx_n,
                                  p2i_sx_l, p2i_sx_w, p2i_sx_o);
// synthesis translate_on
always @(posedge clk) begin : fsm_main
    reg [3:0] wd_pick;                   // M5: the source of ram_wd for this cycle's write
    reg [7:0] wd_b;
    reg       wd_sgn;
    reg [3:0] op_pick, ob_pick;          // M6: the writes of opb and obuf for this cycle
    reg [3:0] wd_old, ob_old;            // P2i Lab (wdgo): the former picks of S_OPW / S_WB, for the check
    // P2i Lab (wbnum, space only, 2026-12-23): a state says only what happens: a register written (we_n), its mark cleared (ck_n), a push
    // (pu_n: top - 1, the new top's mark cleared), a pop (po_n: one register, or the two of d_pops), FFREE, FNINIT..: the top and the marks
    // are made of it once, behind the case (below); the written register's number follows from the state and the class alone (wa_n): it is
    // read only in the clock behind a write. tp_old, em_old, wa_old: the former writes, for the check "P2I WBNUM"; nothing else reads them.
    reg       we_n, ck_n, pu_n, po_n, fr_n, xf_n, in_n, ti_n, el_n, eh_n;
    reg [2:0] tp_old;
    reg [7:0] em_old, wa_old;
    { we_n, ck_n, pu_n, po_n, fr_n, xf_n, in_n, ti_n, el_n, eh_n } = 10'd0;
    tp_old = top; em_old = empty; wa_old = ram_wa;
    wd_pick = WD_NONE; wd_b = 8'd0; wd_sgn = 1'b0;
    op_pick = OP_NONE; ob_pick = OB_NONE;
    wd_old = WD_NONE; ob_old = OB_NONE;
    flags_n = flags; cw_n = cw;                                              // P2i Lab (esreg)
    fl_keep = 1'b0;                                                          // P2i Lab (esgo)
    // synthesis translate_off
    p2i_eg_g = 1'b0;
    // synthesis translate_on
    if (!rst_n) begin
        state   <= S_IDLE;
        empty   <= 8'hFF;
        top     <= 3'd0;
        rmap    <= 24'o76543210;             // Rk in slot k
        cw_n      = 16'h037F;
        flags_n   = 6'd0;
        sf      <= 1'b0;
        cc      <= 4'd0;
        a_start <= 1'b0;
        ram_we  <= 1'b0;
        st_skip_r <= 1'b0;
        st_ex   <= 1'b0;
        st_c1   <= 1'b0;
        st_pe   <= 1'b0;
        i_spec  <= 1'b0;
        p3s_r   <= 1'b0;
        rmv_ld  <= 1'b0;
        rmv_st  <= 1'b0;
        xabs_r  <= 1'b0;                     // P2i Lab (xabs)
        t_on    <= 1'b0;
        t_acc   <= 16'd0;
        t_half  <= 10'd0;
        t_dur   <= 10'd0;
        t_conc  <= 8'd0;
        t_need0 <= 12'sd0;
        t_need1 <= -12'sd1;
        t_need2 <= -12'sd2;
        es_hold <= 1'b0;
        aborted_r <= 1'b0;
        t_idle  <= 25'd0;
        t_take  <= 25'd0;
        t_take_v <= 1'b0;
        t_over  <= 25'd0;
        t_over_v <= 1'b0;
        t_rel   <= 1'b0;
        t_extra <= 4'd0;
        t_done_d <= 1'b0;
        t_waited <= 1'b0;
        t_ecross <= 1'b0;
        ld_first <= 1'b0;
    end else begin
        a_start <= 1'b0;
        t_take_v <= 1'b0;
        t_over_v <= 1'b0;
        ld_first <= 1'b0;
        if (t_rel_now) begin
            t_rel    <= 1'b1;
            t_over   <= (t_ov_cpu[25:24] != 2'd0) ? T_SAT : t_ov_cpu[24:0];
            t_over_v <= 1'b1;
        end else if (t_rel_end) begin
            t_over   <= (t_ov_end[25:24] != 2'd0) ? T_SAT : t_ov_end[24:0];
            t_over_v <= 1'b1;
        end
        t_done_d <= (state != S_IDLE) && t_done;
        t_ecross <= (state != S_IDLE) && t_on && t_done && !t_done_d && t_rel;   // (else the overshoot counts it)
        // a command waits for this FPU while it is busy within its duration (header: c_take), and
        // still waits while the FPU runs beyond it (late): the 486 started it at E
        t_waited <= cmd_valid && (state != S_IDLE) && t_on && (!t_done_d || t_waited);
        // t - E (486 durations), for the start of the next command and the pacer's
        // synchronizations. An instruction that this FPU has not finished at the end of its 486
        // duration counts as finished on the 486 schedule: the time it runs beyond is idle time
        // too (z486, P2i Lab: with `late` the pacer counts it as a delay of the CPU, which the
        // next instructions catch up, within the pacer's credit).
        if (state != S_IDLE)
            t_idle <= (!t_on || !t_done)          ? 25'd0 :
                      (t_ov_fpu[25:24] != 2'd0)   ? T_SAT : t_ov_fpu[24:0];
        else if (!cmd_valid)
            t_idle <= (t_idle_sum[25:24] != 2'd0) ? T_SAT : t_idle_sum[24:0];
        else
            t_idle <= 25'd0;
        // 486 duration: half clocks since the command (the command cycle counts)
        if (state != S_IDLE) begin
            t_acc  <= t_sum[15:0];
            t_half <= t_half_n;
        end
        // the memory operand moves by one unit for each unit taken or sent
        if (ld_take && (state == S_LDIN) || st_take)
            ob_pick = OB_SHIFT;
        // R15: while idle, obuf follows the operand that a command can bring (cmd_opnd): a command
        // with cmd_ld has it there from the next cycle on (obuf holds nothing between instructions)
        // (R19: also in a last state where a command can be taken; the instruction ends there)
        else if ((state == S_IDLE) || acc_ok)
            ob_pick = OB_CMD;
        // P2i Lab: the rate can fall to 0 while an instruction is in its 486 duration (the user
        // sets "CPU Timing" back to Fast in the menu). The duration no longer counts then: t_on
        // falls with it, else t_done never came and the FPU stayed busy for ever (the machine
        // froze). A command taken in this cycle sets t_on from the same rate, below.
        if (t_rate == 17'd0) t_on <= 1'b0;
        case (state)
        // (R19: the command is taken after this case statement, in S_IDLE or in the last state of
        // an instruction)
        S_IDLE: ;

        S_DEC: begin
            // ram_ra = top: ST(0) is ready in the next state. The classes that c_go dispatches
            // at the command do not come here (their branches below are not used)
            case (d_cls)
            CLS_NOP: state <= s_fin;                  // FNOP
            // FPREM, FPREM1, FSCALE; FYL2X, FYL2XP1, FPATAN (microcode)
            CLS_BINARY: state <= S_RD0W;
            CLS_ARITH, CLS_CMP, CLS_LOAD: state <= i_mem ? S_LDIN : S_RD0W;
            CLS_CONST: state <= S_WB;                 // no register to read
            CLS_STORE, CLS_XCH, CLS_UNARY: state <= S_RD0W;
            CLS_FREE: begin
                em_old[p_sti] = 1'b1; fr_n = 1'b1;
                cc[1] <= 1'b0;                          // as a real x87 (the manual: undefined)
                if (d_pops != 2'd0) begin
                    em_old[top] = 1'b1;
                    tp_old = top + 3'd1; po_n = 1'b1;
                end
                state <= s_fin;
            end
            CLS_STACK: begin
                tp_old = (d_sub == 4'd0) ? top + 3'd1 : top - 3'd1;
                if (d_sub == 4'd0) po_n = 1'b1; else pu_n = 1'b1;       // (no register changes: em_k, below)
                cc[1] <= 1'b0;
                state <= s_fin;
            end
            default: begin // CLS_CTRL
                case (d_sub)
                4'd0: begin                             // FNINIT
                    cw_n = 16'h037F; flags_n = 6'd0; sf <= 1'b0; cc <= 4'd0; tp_old = 3'd0; em_old = 8'hFF; in_n = 1'b1;
                    state <= s_fin;
                end
                4'd1: begin                             // FNCLEX
                    flags_n = 6'd0; sf <= 1'b0;
                    state <= s_fin;
                end
                4'd2: state <= S_LDIN;                  // FLDCW
                4'd6, 4'd8: begin                       // FLDENV, FRSTOR
                    e_k <= 7'd0; e_n <= 3'd0; e_r <= 3'd0; e_j <= 4'd0;
                    state <= S_EIN;
                end
                4'd3: begin                             // FNSTCW
                    ob_pick = OB_CW;
                    state <= S_STOUT;
                end
                4'd4: begin                             // FNSTSW m16
                    ob_pick = OB_SW;
                    state <= S_STOUT;
                end
                4'd7, 4'd9: begin                       // FNSTENV, FNSAVE: tags first
                    tcount <= 4'd0;
                    // synthesis translate_off
                    p2i_tw <= 16'hFFFF;
                    // synthesis translate_on
                    state  <= S_TAGS;
                end
                default: state <= s_fin;                // FNSTSW AX: the CPU reads sw
                endcase
            end
            endcase
        end

        S_LDIN: begin
            // P2i Lab (sthold, timing only, 2026-12-24): the three places that look at the CPU's cancel (behind a taken branch's flush and the limit checks: the
            // last signal of a clock) say of themselves that their state stays. "Nothing said" was the register's old value, of every state's bit: the
            // cancel stood in front of all 31 of them, four gates deep. Check "P2I STHOLD" (below the machine): the former next state.
            state <= S_LDIN;
            if (xfer_cancel && (sthold_break_sim != 2'd1)) state <= S_IDLE;
            else if (ld_take && x_last)                         // (the unit was shifted into obuf above; x_left: below)
                state <= (d_cls == CLS_CTRL) ? S_FIN :              // FLDCW: in S_FIN
                         (d_mfmt == MF_F32 || d_mfmt == MF_F64 || d_mfmt == MF_F80) ? S_FCVT : S_CVT;
        end

        S_FCVT: begin
            // FLD m32 / m64 / m80, or the m32 / m64 operand of an arithmetic or compare
            // instruction, without fpu_arith (a denormal goes there); ST(0) is ready
            st0 <= ram_q;
            e0  <= empty[top];
            // (P2i Lab, fildx: or FILD m16 / m32: fi_q in f_ld, no flag)
            if ((d_mfmt != MF_F80) && !f_i && f_cv[81]) state <= S_CVT;    // denormal
            else if (d_cls == CLS_LOAD) begin : fcvt_wb
                // FLD m32 / m64 / m80 (R15): S_WB's work for a memory load, here, on the value
                // f_ld (f_cv[80]: IE, the FLD of a signaling NaN, which it quiets; none for m80)
                reg [2:0] nt;
                reg       ie;
                nt = top - 3'd1;
                ie = (d_mfmt != MF_F80) && !f_i && f_cv[80];
                cc[1] <= !empty[nt];
                if (!empty[nt]) begin
                    // stack overflow
                    flags_n[0] = 1'b1; sf <= 1'b1;
                    if (im) begin
                        tp_old = nt; we_n = 1'b1; wa_old = nt; wd_pick = WD_INDEF; em_old[nt] = 1'b0; pu_n = 1'b1;
                    end
                end else if (ie && !im) flags_n[0] = 1'b1;            // unmasked: nothing pushed
                else begin
                    if (ie) flags_n[0] = 1'b1;
                    tp_old = nt; we_n = 1'b1; wa_old = nt; wd_pick = WD_FLD; em_old[nt] = 1'b0; pu_n = 1'b1;
                end
                state <= s_fin;
            end else if (fcx_go) begin
                // P2i Lab (fcomx): S_WB's work for a compare, here
                cc <= fcx_cc;
                if (d_pops == 2'd1) begin em_old[top] = 1'b1; tp_old = top + 3'd1; po_n = 1'b1; end
                state <= s_fin;
            end else begin
                op_pick = OP_FCV;
                cvt_fl <= { 5'd0, f_cv[80] };                       // (0: an arithmetic operand)
                // arithmetic, compare: S_EXEC's work, here (fpu_arith reads st0 and opb,
                // written in this cycle, in the next one with a_start); not a denormal:
                // no DE to pass on
                a_cvt <= 1'b0; a_zx <= 1'b0; a_jx <= 1'b0; a_keep <= 1'b0;
                if (empty[top]) begin
                    fault <= 1'b1;                                  // stack underflow
                    state <= S_WB;
                end else begin
                    a_op    <= ac_op;
                    a_rev   <= d_rev;
                    a_pc    <= pcf;
                    a_dein  <= 1'b0;
                    a_start <= !e_start;                            // R14-lite: started here
                    state   <= S_OPW;
                end
            end
        end

        S_CVT: begin
            // memory operand to extended; arithmetic operands keep a signaling NaN
            a_zx <= 1'b0;
            if (d_mfmt == MF_BCD) begin
                // FBLD: 18 digits, from the most significant, into opb (the invalid digits
                // A-F count as 10-15, as a real x87)
                op_pick = OP_ZERO;
                bcd_k   <= 6'd17;
                bcd_ph  <= 1'b0;
                bcd_neg <= obuf[79];
                state   <= S_BCDLD;
            end else begin
                a_op    <= cvt_op;
                a_cvt   <= 1'b1;
                a_rev   <= 1'b0;
                a_pc    <= 2'd3;
                a_keep  <= (d_cls != CLS_LOAD);
                a_dein  <= 1'b0;
                a_start <= !e_start;                                // R14-lite: started here
                state   <= S_CVTW;
            end
        end

        S_BCDLD: begin
            // opb x 10, then + or - the digit (a negative number is built negative)
            op_pick = OP_BCDS;
            bcd_ph    <= !bcd_ph;
            if (bcd_ph) begin
                if (bcd_k == 6'd0) begin
                    // the integer to extended (FILD)
                    a_op    <= A_FROMI;
                    a_cvt   <= 1'b1;
                    a_rev   <= 1'b0;
                    a_pc    <= 2'd3;
                    a_keep  <= 1'b0;
                    a_dein  <= 1'b0;
                    a_start <= 1'b1;
                    state   <= S_CVTW;
                end else bcd_k <= bcd_k - 6'd1;
            end
        end

        S_CVTW: if (cvtw_wb) begin : cvtw_load
            // R21: FILD, FBLD, FLD m32 / m64 of a denormal: S_WB's work for a memory load, here,
            // on the converted value (FBLD of a negative zero: -0); what S_RD0W did for it too
            reg [2:0]  nt;
            reg        v_nz;                 // M5: FBLD of a negative zero writes -0
            nt = top - 3'd1;
            v_nz = ((d_mfmt == MF_BCD) && bcd_neg && !a_z_r[63] && (r21_break_sim != 3'd2));      // (busv: zero, from its conversion)
            st0 <= ram_q;
            e0  <= empty[top];
            a_cvt <= 1'b0; a_zx <= 1'b0; a_jx <= 1'b0; a_keep <= 1'b0;
            if (!empty[nt]) begin
                // stack overflow
                flags_n[0] = 1'b1; sf <= 1'b1; cc[1] <= 1'b1;
                if (im) begin
                    tp_old = nt; we_n = 1'b1; wa_old = nt; wd_pick = WD_INDEF; em_old[nt] = 1'b0; pu_n = 1'b1;
                end
            end else if (((a_ie && !im) || (a_de && !dm && fldde_off_sim)) && (r21_break_sim != 3'd4)) begin
                // signaling NaN (IE) of FLD m32/m64, unmasked: stop, C1 = 0 (nothing pushed; see S_WB)
                if (a_ie && !im) flags_n[0] = 1'b1; else flags_n[1] = 1'b1;
                cc[1] <= 1'b0;
            end else begin
                flags_n = flags | a_flags;
                cc[1] <= 1'b0;
                tp_old = nt; we_n = 1'b1; wa_old = nt; wd_pick = v_nz ? WD_NZERO : WD_AZ; em_old[nt] = 1'b0; pu_n = 1'b1;
            end
            state <= s_fin;
        end else if (a_done) begin
            // FBLD of a negative zero: -0
            op_pick = ((d_mfmt == MF_BCD) && bcd_neg && !a_z_r[63]) ? OP_NZERO : OP_AZ;       // (with +p2i_r21_off only)
            cvt_fl <= a_flags;
            state  <= S_RD0W;                                       // ram_ra = top meanwhile
        end

        S_RD0: state <= S_RD0W;                                     // (unused) ram_ra = top

        S_RD0W: begin
            // ST(0) (ram_q: forwarded when it was written in the command cycle)
            st0 <= ram_q;
            e0  <= empty[top];
            if (i_ftst) op_pick = OP_ZERO;                               // FTST compares with 0
            // 486 durations that depend on ST(0): FST / FSTP m32, m64 of a zero (notes 1, 2);
            // FSIN, FCOS, FSINCOS, FPTAN of |x| > pi/4 (note 7); ram_qt: M1 above
            if ((d_cls == CLS_STORE) && i_mem && !empty[top] && is_zero(ram_qt) &&
                (d_mfmt == MF_F32 || d_mfmt == MF_F64)) begin
                t_dur   <= ((d_mfmt == MF_F32) ? 10'd54 : 10'd52) + { 6'd0, t_extra };
                t_need0 <= $signed(((d_mfmt == MF_F32) ? 12'd54 : 12'd52) + { 8'd0, t_extra }) -
                           $signed({ 4'd0, t_conc });                                  // (M2)
                t_need1 <= $signed(((d_mfmt == MF_F32) ? 12'd53 : 12'd51) + { 8'd0, t_extra }) -
                           $signed({ 4'd0, t_conc });
                t_need2 <= $signed(((d_mfmt == MF_F32) ? 12'd52 : 12'd50) + { 8'd0, t_extra }) -
                           $signed({ 4'd0, t_conc });
            end
            if ((d_cls == CLS_UNARY) && (d_sub >= 4'd6) && (d_sub <= 4'd9) && !empty[top]) begin
                t_dur   <= t_dur + { 2'd0, pi4_bits(ram_qt), 1'b0 };
                t_need0 <= t_need0 + $signed({ 4'd0, pi4_bits(ram_qt), 1'b0 });               // (M2)
                t_need1 <= t_need1 + $signed({ 4'd0, pi4_bits(ram_qt), 1'b0 });
                t_need2 <= t_need2 + $signed({ 4'd0, pi4_bits(ram_qt), 1'b0 });
            end
            // FST / FSTP m32, m64: the image of ST(0), stored when it is exact (st_ex below);
            // otherwise the write-back puts the result of fpu_arith (or an indefinite) in its place
            // (P2i Lab, fistx: and FIST / FISTP m16, m32)
            if ((d_cls == CLS_STORE) && i_mem && ((d_mfmt == MF_F32) || (d_mfmt == MF_F64) || fistx_st))
                ob_pick = OB_STX;
            // ram_ra = ST(i)
`ifdef P2I_CORE_FAST
            if (rmv_ld) begin
                // P2i Lab (regmv): S_WB's work for FLD ST(i), here: ST(i) came from port 2
                cc[1] <= 1'b0;
                tp_old = p_m1; we_n = 1'b1; wa_old = { 5'd0, p_m1 }; wd_pick = WD_RAMQ2; em_old[p_m1] = 1'b0; pu_n = 1'b1;
                state <= s_fin;
            end else if (rmv_st) begin
                // ...and for FST / FSTP ST(i)
                cc[1] <= 1'b0;
                we_n = 1'b1; wa_old = { 5'd0, p_sti }; wd_pick = WD_RAMQ; em_old[p_sti] = 1'b0; ck_n = 1'b1;
                if (d_pops != 2'd0) begin em_old[top] = 1'b1; tp_old = top + 3'd1; po_n = 1'b1; end
                state <= s_fin;
            end else if (fcx_go) begin
                // P2i Lab (fcomx): S_WB's work for a compare with ST(i), here
                cc <= fcx_cc;
                if (d_pops == 2'd1) begin em_old[top] = 1'b1; tp_old = top + 3'd1; end
                if (d_pops == 2'd2) begin em_old[top] = 1'b1; em_old[p_st1] = 1'b1; tp_old = top + 3'd2; end
                po_n = (d_pops != 2'd0);
                state <= s_fin;
            end else if (e_rd0w_rr) begin
                // R26 (P2i Lab, rd2): S_RDIW's work for a register arithmetic / compare form, here:
                // ST(i) came from port 2 (ram_q2, x1) and fpu_arith starts in this cycle (e_start).
                // opb is not written: fpu_arith reads its operands only in its start cycle, and
                // nothing after S_OPW reads opb for these forms. (ST(i) is still read here, at
                // ram_ra: RD2-CHECK compares it with ram_q2 in the next cycle.)
                ei <= 1'b0;                                     // ST(i) valid (e_rd0w_rr)
                a_cvt <= 1'b0; a_zx <= 1'b0; a_jx <= 1'b0; a_keep <= 1'b0;
                a_op    <= ac_op;
                a_rev   <= d_rev;
                a_pc    <= pcf;
                a_dein  <= 1'b0;
                a_start <= 1'b0;                                // started here (e_start)
                state   <= S_OPW;
            end else
`endif
            if (!(i_mem || d_cls == CLS_CONST || d_cls == CLS_UNARY || i_ftst || (d_cls == CLS_STORE)))
                state <= S_RDIW;
            else if ((d_cls == CLS_UNARY) && (d_sub >= 4'd5))
                state <= S_EXEC;                                    // FXTRACT, microcode
            else begin
                // S_EXEC's work, here (fpu_arith reads st0 and opb, written in this cycle, in the
                // next one with a_start); ST(0) empty: empty[top] (e0 from the next cycle)
                a_cvt <= 1'b0; a_zx <= 1'b0; a_jx <= 1'b0; a_keep <= 1'b0;
                case (d_cls)
                CLS_ARITH, CLS_CMP: begin
                    // a memory operand (integer, or a denormal m32 / m64), or FTST
                    if (empty[top]) begin
                        fault <= 1'b1;                              // stack underflow
                        state <= S_WB;
                    end else begin
                        // a memory operand that was a denormal (m32 / m64): DE by the rules of
                        // fpu_arith (none with a NaN, an invalid operand or a division by zero)
                        a_op    <= ac_op;
                        a_rev   <= d_rev;
                        a_pc    <= pcf;
                        a_dein  <= i_mem && cvt_fl[1];
                        a_start <= !e_start;                        // R14-lite: started here
                        state   <= S_OPW;
                    end
                end
                CLS_STORE: begin
                    if (empty[top] && !i_fstp1) begin
                        fault <= 1'b1;
                        state <= S_WB;
                    end else if (!i_mem || d_mfmt == MF_F80) begin
                        state <= S_WB;                              // FST(P) ST(i), FSTP m80
                    end else begin
                        // FST m32/m64, FIST; FBSTP rounds to a 64-bit integer first. FST m32 /
                        // m64 of an exact value: no fpu_arith, S_OPW writes the image back at
                        // once (st_ex)
                        a_op    <= st_op;
                        a_rev   <= 1'b0;
                        a_pc    <= 2'd3;
                        a_dein  <= 1'b0;
                        a_start <= !st_xr_ok && !e_start;           // R14-lite: integers started here
                        st_ex   <= st_xr_ok;                        // (R29: or rounded, fst_r32)
                        st_c1   <= (st_r_ok && st_r[33]) || (st_i_ok && st_i[33]);
                        st_pe   <= (st_r_ok && st_r[32]) || (st_i_ok && st_i[32]);
                        // P2i Lab (esgo): the rounded image's PE, if the store goes
                        if (st_xr_ok && !r21_off_sim && ((st_r_ok && st_r[32]) || (st_i_ok && st_i[32]))) begin
                            flags_n[5] = 1'b1;
                            fl_keep    = i_spec && !spec_go && (r21_break_sim != 3'd3) && !esgo_break_sim;
                            // synthesis translate_off
                            p2i_eg_g   = i_spec && !spec_go && (r21_break_sim != 3'd3);
                            // synthesis translate_on
                        end
                        if (st_xr_ok && (!i_spec || spec_go || (r21_break_sim == 3'd3)) && !r21_off_sim) begin
                            // R21: the exact image goes out from the next cycle on (S_OPW's
                            // write-back of st_ex: no flag, C1 = 0), once the destination is
                            // checked (R29: a rounded one with its C1 and PE, PE masked)
                            cc[1] <= (st_r_ok && st_r[33]) || (st_i_ok && st_i[33]);
                            state <= S_STOUT;
                        end else
                            state <= S_OPW;
                    end
                end
                CLS_UNARY: begin
                    // FCHS, FABS, FXAM, FSQRT, FRNDINT
                    ovf_f <= 1'b0;
                    if (empty[top] && d_sub != 4'd2) begin
                        fault <= 1'b1;
                        state <= S_WB;
                    end else if (d_sub == 4'd3 || d_sub == 4'd4) begin
                        a_op    <= (d_sub == 4'd3) ? A_SQRT : A_RNDINT;
                        a_rev   <= 1'b0;
                        a_pc    <= pcf;
                        a_dein  <= 1'b0;
                        a_start <= !e_start;                        // R14-lite: started here
                        state   <= S_OPW;
                    end else state <= S_WB;                         // FCHS, FABS, FXAM
                end
                default: state <= S_WB;                             // FILD, FBLD, FLD of a denormal
                endcase
            end
        end

        S_RDIW: begin
            op_pick = OP_RAMQ;
            ei  <= empty[(d_cls == CLS_BINARY) ? p_st1 : p_sti];
            // FPREM, FPREM1: the quotient bits of the step
            if ((d_cls == CLS_BINARY) && (d_sub <= 4'd1) && !e0 && !empty[p_st1]) begin
                t_dur   <= t_dur + { 1'b0, prem_half(st0, ram_qt, d_sub[0]) };   // (M1)
                t_need0 <= t_need0 + $signed({ 3'd0, prem_half(st0, ram_qt, d_sub[0]) });   // (M2)
                t_need1 <= t_need1 + $signed({ 3'd0, prem_half(st0, ram_qt, d_sub[0]) });
                t_need2 <= t_need2 + $signed({ 3'd0, prem_half(st0, ram_qt, d_sub[0]) });
            end
            // FLD ST(i), FXCH: nothing to run; FPREM ... FPATAN: S_EXEC
            if (d_cls == CLS_LOAD || d_cls == CLS_XCH) state <= S_WB;
            else if (d_cls == CLS_BINARY) state <= S_EXEC;
            else begin
                // arithmetic, compare with ST(i): S_EXEC's work, here (fpu_arith reads opb,
                // written in this cycle, in the next one with a_start)
                a_cvt <= 1'b0; a_zx <= 1'b0; a_jx <= 1'b0; a_keep <= 1'b0;
                if (e0 || empty[p_sti]) begin
                    fault <= 1'b1;                                  // stack underflow
                    state <= S_WB;
                end else begin
                    a_op    <= ac_op;
                    a_rev   <= d_rev;
                    a_pc    <= pcf;
                    a_dein  <= 1'b0;
                    a_start <= !e_start;                            // R14-lite: started here
                    state   <= S_OPW;
                end
            end
        end

        // FPREM, FPREM1, FSCALE, FXTRACT and the microcode instructions (the others do this
        // state's work in their operand state: S_FCVT, S_RD0W, S_RDIW)
        S_EXEC: begin
            a_cvt  <= 1'b0;
            a_zx   <= 1'b0;
            a_jx   <= 1'b0;
            a_keep <= 1'b0;
            // microcode registers for the transcendental instructions
            mj <= 16'd0; mq <= 3'd0; mcmp <= 4'd0; mexc <= 3'd0; mrf <= 3'd0; mc1 <= 1'b0;
            mnegf <= 1'b0; mc2s <= 1'b0;
            case (d_cls)
            CLS_BINARY: begin
                // FPREM, FPREM1, FSCALE: ST(0) with ST(1); FYL2X, FYL2XP1, FPATAN: microcode
                if (e0 || ei) begin
                    fault <= 1'b1;
                    state <= S_WB;
                end else if (d_sub >= 4'd3) begin
                    upc   <= (d_sub == 4'd3) ? UC_FYL2X : (d_sub == 4'd4) ? UC_FYL2XP1 : UC_FPATAN;
                    state <= S_MCF;
                end else begin
                    a_op    <= (d_sub == 4'd0) ? A_PREM : (d_sub == 4'd1) ? A_PREM1 : A_SCALE;
                    a_rev   <= 1'b0;
                    a_pc    <= 2'd3;
                    a_dein  <= 1'b0;
                    a_start <= 1'b1;
                    state   <= S_OPW;
                end
            end
            default: begin // CLS_UNARY: FXTRACT, F2XM1, FSIN, FCOS, FSINCOS, FPTAN
                ovf_f <= 1'b0;
                if (e0 && d_sub != 4'd2) begin
                    fault <= 1'b1;
                    state <= S_WB;
                end else if (d_sub == 4'd10) begin
                    // FXTRACT pushes: ST(7) must be empty
                    if (!empty[top - 3'd1]) begin
                        fault <= 1'b1;
                        ovf_f <= 1'b1;
                        state <= S_WB;
                    end else begin
                        a_op    <= A_XTRACT;
                        a_rev   <= 1'b0;
                        a_pc    <= 2'd3;
                        a_dein  <= 1'b0;
                        a_start <= 1'b1;
                        state   <= S_OPW;
                    end
                end else if (d_sub >= 4'd5) begin
                    // F2XM1, FSIN, FCOS, FSINCOS, FPTAN: microcode; FSINCOS and FPTAN push
                    // (the stack checks first, then the operand range: a real x87)
                    if ((d_sub == 4'd8 || d_sub == 4'd9) && !empty[p_m1]) begin
                        fault <= 1'b1;
                        ovf_f <= 1'b1;
                        state <= S_WB;
                    end else begin
                        upc   <= (d_sub == 4'd5) ? UC_F2XM1 : (d_sub == 4'd6) ? UC_FSIN :
                                 (d_sub == 4'd7) ? UC_FCOS : (d_sub == 4'd8) ? UC_FSINCOS : UC_FPTAN;
                        state <= S_MCF;
                    end
                end else state <= S_WB;
            end
            endcase
        end

        //------------------------------------------------------------------ microcode
        // uw <= ROM[upc]. A checkpoint: an interrupt abandons the instruction here (nothing
        // but the temporaries written; the CPU runs it again)
        S_MCF: if (abort_req) begin
            aborted_r <= 1'b1;
            state     <= S_IDLE;
        end else state <= S_MCD;

        S_MCD: begin
            // control micro-instructions; the others read A (ram_ra = u_pa). upc moves only
            // when a micro-instruction ends: uw is read from the ROM at upc every cycle
            case (u_op)
            U_JMP:  begin upc <= u_imm; state <= S_MCF; end
            U_BCMP: begin upc <= ((mcmp & uw[22:19]) != 4'd0) ? u_imm : upc + 10'd1; state <= S_MCF; end
            U_BQ:   begin upc <= ((mq & uw[21:19]) == uw[25:23]) ? u_imm : upc + 10'd1; state <= S_MCF; end
            U_SETJ: begin
                mj    <= u_imm[9] ? (mj + { {7{u_imm[8]}}, u_imm[8:0] }) : { {7{u_imm[8]}}, u_imm[8:0] };
                upc   <= upc + 10'd1;
                state <= S_MCF;
            end
            U_SETX: begin
                mexc  <= mexc | u_imm[2:0];
                mrf   <= mrf | { u_imm[5], u_imm[4], 1'b0 };
                if (u_imm[6]) mc2s <= 1'b1;
                if (u_imm[8]) mnegf <= !u_imm[9];
                upc   <= upc + 10'd1;
                state <= S_MCF;
            end
            U_END:  state <= S_MCE;
            default: state <= S_MCA;
            endcase
        end

        S_MCA: begin
            // A ready (st0); B read (ram_ra = u_pb) when the micro-instruction uses it
            st0   <= ram_q;
            state <= u_oneop ? S_MCX : S_MCB;
        end

        S_MCB: begin
            op_pick = OP_RAMQ;
            state <= S_MCX;
        end

        S_MCX: begin
            // st0 = A, opb = B
            case (u_op)
            U_MOV: begin : mc_mov
                reg [79:0] v;
                v = st0;
                if (!u_imm[3] || mnegf)
                    case (u_imm[2:0])
                    3'd1:    v[79] = !st0[79];
                    3'd2:    v[79] = 1'b0;
                    3'd4:    v[79] = opb[79] ^ u_imm[4];
                    default: ;
                    endcase
                we_n = 1'b1; wa_old = { 5'd1, u_d[2:0] }; wd_sgn = v[79]; wd_pick = WD_ST0S;
                upc    <= upc + 10'd1;
                state  <= S_MCF;
            end
            U_BCL: begin
                upc   <= ((s0_cl & uw[26:19]) != 8'd0) ? u_imm : upc + 10'd1;
                state <= S_MCF;
            end
            default: begin
                // an fpu_arith operation (FROMJ: FILD of J)
                a_op    <= (u_op == U_FROMJ) ? A_FROMI : u_op;
                a_cvt   <= (u_op == U_FROMJ);
                a_jx    <= (u_op == U_FROMJ);
                a_zx    <= 1'b0;
                a_rev   <= 1'b0;
                a_pc    <= 2'd3;
                a_keep  <= 1'b0;
                a_dein  <= 1'b0;
                m_rc1   <= uw[10];
                m_fin   <= uw[12];
                a_start <= 1'b1;
                state   <= S_MCW;
            end
            endcase
        end

        S_MCW: if (a_done) begin
            case (u_op)
            // (busv: a compare's result and an integer never come early: the held ones)
            A_CMP:  mcmp <= { a_z_r[2], !a_z_r[2] && !a_z_r[1] && !a_z_r[0], a_z_r[1], a_z_r[0] };
            A_TOI16: mj  <= a_z_r[15:0];
            default: begin
                if (u_op == A_XTRACT) mj <= a_zexp;
                // TRED: the quotient bits of |x|, negated for a negative x
                if (u_op == U_TRED) mq <= st0[79] ? (3'd0 - a_q[2:0]) : a_q[2:0];
                if (u_d[3] == 1'b0) begin
                    we_n = 1'b1; wa_old = { 5'd1, u_d[2:0] }; wd_pick = WD_AZ;
                end
            end
            endcase
            if (uw[11]) mexc <= mexc | { a_ze, a_de, a_ie };
            if (uw[12]) begin
                mrf <= mrf | { a_pe, a_ue, a_oe };
                mc1 <= a_c1;
            end
            upc   <= upc + 10'd1;
            state <= S_MCF;
        end

        // END: ram_ra = T7. The results wait for the end of the 486 duration (about a clock
        // before it); until then an interrupt can still abandon the instruction
        S_MCE: if (abort_req) begin
            aborted_r <= 1'b1;
            state     <= S_IDLE;
        end else if (!t_on || ({ 1'b0, t_half_n } + 11'd2 >= { 1'b0, t_dur })) state <= S_MCE2;

        S_MCE2: begin : mc_end
            // END: IE, ZE or DE unmasked stops the instruction (that flag alone, C1 = 0);
            // else the flags, C1, C2 and the results (T7, then T6 pushed)
            reg stop;
            stop = (mexc[0] && !im) || (mexc[2] && !zm) || (mexc[1] && !dm);
            if (uw[3]) cc[2] <= 1'b0;
            if (mc2s)  cc[2] <= 1'b1;
            state <= s_fin;
            if (stop) begin
                if (mexc[0] && !im)      flags_n[0] = 1'b1;
                else if (mexc[2] && !zm) flags_n[2] = 1'b1;
                else                     flags_n[1] = 1'b1;
                cc[1] <= 1'b0;
            end else begin
                flags_n = flags | { mrf[2], mrf[1], mrf[0], mexc[2], mexc[1], mexc[0] };
                cc[1] <= mc1;
                case (uw[2:0])
                3'd0: begin                             // ST(0) = T7
                    we_n = 1'b1; wa_old = { 5'd0, top }; wd_pick = WD_RAMQ;
                end
                3'd1: begin                             // ST(1) = T7, pop
                    we_n = 1'b1; wa_old = { 5'd0, p_st1 }; wd_pick = WD_RAMQ;
                    em_old[top] = 1'b1; tp_old = top + 3'd1; po_n = 1'b1;
                end
                3'd2, 3'd3: begin                       // ST(0) = T7, push T6
                    we_n = 1'b1; wa_old = { 5'd0, top }; wd_pick = WD_RAMQ;
                    state  <= S_MCE3;
                end
                default: ;                              // nothing written (C2 = 1, F2XM1 out of range)
                endcase
            end
        end

        S_MCE3: begin
            tp_old = p_m1; pu_n = 1'b1;
            we_n = 1'b1; wa_old = { 5'd0, p_m1 }; wd_pick = WD_RAMQ; em_old[p_m1] = 1'b0;
            state  <= s_fin;
        end

        // S_OPW waits for fpu_arith and writes the results back in the cycle of its done (z and
        // the flags are valid then, and held until the next start); an exact FST m32 / m64
        // (st_ex) has its result in obuf and does not wait. A memory store started ahead of its
        // destination check (i_spec) changes nothing before the CPU's go: it waits in S_WB with
        // its result, or is dropped
        S_OPW, S_WB: begin
        // P2i Lab (wdgo, timing only, 2026-12-17): what the register file's write data (ram_wd) and a store's output buffer
        // (obuf) take here is chosen by registers only, in every clock of these states: fpu_arith's done, the CPU's go to a
        // store (its limit, page and branch checks) and an unmasked exception decide only whether the write is made (ram_we,
        // the next state). ram_wd is read only in the clock with ram_we, obuf only from S_STOUT or S_BCDST on (which fills it
        // itself). Check "P2I WDGO": the same source as before in every clock that had one.
        case (d_cls)
        CLS_ARITH, CLS_BINARY, CLS_CMP: wd_pick = (fault && (wdgo_break_sim != 2'd1)) ? WD_INDEF : WD_AZ;       // (CLS_CMP writes nothing)
        CLS_LOAD, CLS_CONST: wd_pick = (!empty[p_m1] || (!i_mem && (d_cls == CLS_LOAD) && empty[p_sti])) ? WD_INDEF :
                                       (d_cls == CLS_CONST) ? WD_KONST : WD_OPB;
        CLS_XCH: wd_pick = ei ? WD_INDEF : WD_OPB;
        CLS_STORE: begin
            wd_pick = fault ? WD_INDEF : WD_ST0;                    // FST(P) ST(i)
            if (i_mem) begin
                if (fault)                   ob_pick = OB_INDM;
                else if (d_mfmt == MF_F80)   ob_pick = OB_ST0;
                else if (d_mfmt == MF_BCD) begin                    // FBSTP
                    ob_pick = OB_INDEF;                             // (for a_ie: else S_BCDST fills it, from opb)
                    op_pick = OP_AZ;
                end
                else if (!st_ex)             ob_pick = (wdgo_break_sim == 2'd2) ? OB_ST0 : OB_AZ;
            end
        end
        default: begin                                              // CLS_UNARY
            wd_sgn  = (d_sub == 4'd0) ? !st0[79] : 1'b0;
            wd_pick = fault ? WD_INDEF : ((d_sub == 4'd0) || (d_sub == 4'd1)) ? WD_ST0S :
                      ((d_sub == 4'd10) && (fxam_r == 3'b100)) ? WD_MINF :                       // (xtcls)
                      ((d_sub == 4'd10) && (fxam_r == 3'b011)) ? WD_PINF : WD_AZ;
        end
        endcase
        if ((state == S_OPW) && !a_done && !st_ex) begin
            // fpu_arith works
        end else if ((d_cls == CLS_STORE) && i_mem) begin : wb_store
            reg stop;
            // P2i Lab (esgo): its flags, if the store goes
            if (fault)                  flags_n[0] = 1'b1;
            else if (d_mfmt == MF_F80)  ;                                    // none
            else if (d_mfmt == MF_BCD)  begin if (a_ie) flags_n[0] = 1'b1; end
            else if (st_ex)             begin if (st_pe) flags_n[5] = 1'b1; end
            else                        flags_n = flags | a_flags;
            fl_keep = i_spec && !spec_go && !esgo_break_sim;
            // synthesis translate_off
            p2i_eg_g = i_spec && !spec_go;
            // synthesis translate_on
            if (i_spec && !spec_go) begin
                // P2i Lab (wbhold, timing only, 2026-12-17): only a store to memory is started ahead of its check (cmd_spec),
                // so only such a store waits here: the CPU's go (its limit, page and branch checks) no longer stands in front
                // of the results that the other classes write. Check "P2I WBHOLD" (simulation).
                state <= ((state == S_WB) && xfer_cancel && (sthold_break_sim != 2'd2)) ? S_IDLE : S_WB;               // (sthold)
            end else begin
                state <= S_STOUT;
                if (fault) begin
                    sf <= 1'b1; cc[1] <= 1'b0;                          // (esgo: IE above)
                    ob_old = OB_INDM;
                    st_skip_r <= !im;
                    abort     <= !im;
                end else if (d_mfmt == MF_F80) begin
                    ob_old = OB_ST0;
                    cc[1] <= 1'b0;
                end else if (d_mfmt == MF_BCD) begin
                    // FBSTP: the integer rounded with RC (fpu_arith, as FISTP m64); IE for a
                    // NaN, an infinity or 2^63 and more, then |x| < 10^18 in S_BCDST
                    cc[1] <= a_c1;
                    if (a_ie) begin
                        ob_old = OB_INDEF;                         // packed decimal indefinite (esgo: IE above)
                        st_skip_r <= !im;
                        abort     <= !im;
                    end else begin
                        cvt_fl  <= a_flags;                         // PE, once the range is checked
                        bcd_neg <= st0[79];
                        bcd_ph  <= 1'b0;
                        state   <= S_BCDST;
                    end
                end else if (st_ex) begin
                    // FST m32 / m64 of an exact value: the image is in obuf; no flag, C1 = 0
                    // (as fpu_arith gives it); R29: of a value rounded by fst_r32, its C1 and PE
                    cc[1] <= st_c1;                                 // (esgo: PE above)
                end else begin
                    stop = (a_ie && !im) || (a_oe && !om && (st_op == A_TOF32 || st_op == A_TOF64)) ||
                           (a_ue && !um && (st_op == A_TOF32 || st_op == A_TOF64));
                    cc[1] <= a_c1;                                  // (esgo: the flags above)
                    ob_old = OB_AZ;
                    st_skip_r <= stop;
                    abort     <= stop;
                end
            end
        end else begin
            case (d_cls)
            CLS_ARITH: begin : wb_arith
                reg [2:0] dst;
                reg       stop;
                dst = wb_dst;                                // (P2i Lab, xabs: through an FXCH done meanwhile)
                if (fault) begin
                    flags_n[0] = 1'b1; sf <= 1'b1; cc[1] <= 1'b0;
                    if (im) begin
                        we_n = 1'b1; wa_old = dst; wd_old = WD_INDEF; em_old[dst] = 1'b0; ck_n = 1'b1;
                        if (d_pops != 2'd0) begin em_old[top] = 1'b1; tp_old = top + 3'd1; po_n = 1'b1; end
                    end
                end else begin
                    // IE, ZE or DE unmasked: that flag alone, C1 = 0, nothing written or popped
                    stop = (a_ie && !im) || (a_ze && !zm) || (a_de && !dm);
                    if (a_ie && !im)      flags_n[0] = 1'b1;
                    else if (a_ze && !zm) flags_n[2] = 1'b1;
                    else if (a_de && !dm) flags_n[1] = 1'b1;
                    else                  flags_n = flags | a_flags;
                    if (stop) cc[1] <= 1'b0;
                    else begin
                        we_n = 1'b1; wa_old = dst; wd_old = WD_AZ; em_old[dst] = 1'b0;     // (wbnum: a valid register already: no ck_n)
                        cc[1]  <= a_c1 && (!xabs_r || (xabs_break_sim == 2'd2));       // (xabs: C1 = 0 after an FXCH)
                        if (d_pops != 2'd0) begin em_old[top] = 1'b1; tp_old = top + 3'd1; po_n = 1'b1; end
                    end
                end
                state <= s_fin;
            end
            CLS_CMP: begin : wb_cmp
                reg stop;
                // the condition codes are set, masked or not: unordered (C3 C2 C0 = 111) for a
                // stack fault, a NaN or an invalid operand (486 manual, as a real x87); C1 = 0.
                // IE or DE unmasked: no pop
                cc[1] <= 1'b0;
                if (fault) begin
                    flags_n[0] = 1'b1; sf <= 1'b1;
                    cc[3] <= 1'b1; cc[2] <= 1'b1; cc[0] <= 1'b1;
                    if (im) begin
                        if (d_pops == 2'd1) begin em_old[top] = 1'b1; tp_old = top + 3'd1; end
                        if (d_pops == 2'd2) begin em_old[top] = 1'b1; em_old[p_st1] = 1'b1; tp_old = top + 3'd2; end
                        po_n = (d_pops != 2'd0);
                    end
                end else begin
                    stop = (a_ie && !im) || (a_de && !dm);
                    if (a_ie && !im)      flags_n[0] = 1'b1;
                    else if (a_de && !dm) flags_n[1] = 1'b1;
                    else                  flags_n = flags | a_flags;
                    cc[3] <= a_z_r[1] || a_z_r[2];      // equal or unordered (busv: never an early result)
                    cc[2] <= a_z_r[2];                  // unordered
                    cc[0] <= a_z_r[0] || a_z_r[2];      // less or unordered
                    if (!stop) begin
                        if (d_pops == 2'd1) begin em_old[top] = 1'b1; tp_old = top + 3'd1; end
                        if (d_pops == 2'd2) begin em_old[top] = 1'b1; em_old[p_st1] = 1'b1; tp_old = top + 3'd2; end
                        po_n = (d_pops != 2'd0);
                    end
                end
                state <= s_fin;
            end
            CLS_LOAD, CLS_CONST: begin : wb_load
                reg [2:0] nt;
                reg       srcuf;
                nt    = top - 3'd1;
                srcuf = !i_mem && (d_cls == CLS_LOAD) && empty[p_sti];
                if (srcuf) begin
                    // FLD ST(i) of an empty register: stack underflow, checked first (a real
                    // x87: C1 = 0 even when the push also overflows)
                    flags_n[0] = 1'b1; sf <= 1'b1; cc[1] <= 1'b0;
                    if (im) begin
                        tp_old = nt; we_n = 1'b1; wa_old = nt; wd_old = WD_INDEF; em_old[nt] = 1'b0; pu_n = 1'b1;
                    end
                end else if (!empty[nt]) begin
                    // stack overflow
                    flags_n[0] = 1'b1; sf <= 1'b1; cc[1] <= 1'b1;
                    if (im) begin
                        tp_old = nt; we_n = 1'b1; wa_old = nt; wd_old = WD_INDEF; em_old[nt] = 1'b0; pu_n = 1'b1;
                    end
                end else if ((cvt_fl[0] && !im) || (cvt_fl[1] && !dm && fldde_off_sim)) begin
                    // signaling NaN (IE) of FLD m32/m64, unmasked: stop, C1 = 0 (a denormal: fldde, above)
                    if (cvt_fl[0] && !im) flags_n[0] = 1'b1; else flags_n[1] = 1'b1;
                    cc[1] <= 1'b0;
                end else begin
                    flags_n = flags | cvt_fl;
                    cc[1] <= 1'b0;
                    tp_old = nt; we_n = 1'b1; wa_old = nt; em_old[nt] = 1'b0; pu_n = 1'b1;
                    wd_old = (d_cls == CLS_CONST) ? WD_KONST : WD_OPB;
                end
                state <= s_fin;
            end
            CLS_STORE: begin
                if (!i_mem) begin
                    // FST(P) ST(i)
                    if (fault) begin
                        flags_n[0] = 1'b1; sf <= 1'b1; cc[1] <= 1'b0;
                        if (im) begin
                            we_n = 1'b1; wa_old = p_sti; wd_old = WD_INDEF; em_old[p_sti] = 1'b0; ck_n = 1'b1;
                            if (d_pops != 2'd0) begin em_old[top] = 1'b1; tp_old = top + 3'd1; po_n = 1'b1; end
                        end
                    end else begin
                        cc[1] <= 1'b0;
                        if (!e0) begin                  // FSTP1 of an empty ST(0): the pop only
                            we_n = 1'b1; wa_old = p_sti; wd_old = WD_ST0; em_old[p_sti] = 1'b0; ck_n = 1'b1;
                        end
                        if (d_pops != 2'd0) begin
                            // FSTP (FSTP ST(0) empties ST(0) after writing it)
                            em_old[top] = 1'b1;
                            tp_old = top + 3'd1; po_n = 1'b1;
                        end
                    end
                    state <= s_fin;
                end
            end
            CLS_BINARY: begin : wb_bin
                reg stop;
                if (fault) begin
                    flags_n[0] = 1'b1; sf <= 1'b1; cc[1] <= 1'b0;
                    if (d_sub <= 4'd1) cc[2] <= 1'b0;
                    if (im) begin
                        if (d_sub >= 4'd3) begin
                            // FYL2X, FYL2XP1, FPATAN: ST(1) = the indefinite, pop
                            we_n = 1'b1; wa_old = { 5'd0, p_st1 }; wd_old = WD_INDEF; em_old[p_st1] = 1'b0; ck_n = 1'b1;
                            em_old[top] = 1'b1; tp_old = top + 3'd1; po_n = 1'b1;
                        end else begin
                            we_n = 1'b1; wa_old = top; wd_old = WD_INDEF; em_old[top] = 1'b0; ck_n = 1'b1;
                        end
                    end
                end else begin
                    // IE or DE unmasked: that flag alone, C1 = 0 (FPREM: C2 = 0), ST(0) unchanged
                    stop = (a_ie && !im) || (a_de && !dm);
                    if (a_ie && !im)      flags_n[0] = 1'b1;
                    else if (a_de && !dm) flags_n[1] = 1'b1;
                    else                  flags_n = flags | a_flags;
                    if (stop) begin
                        cc[1] <= 1'b0;
                        if (d_sub != 4'd2) cc[2] <= 1'b0;
                    end else begin
                        we_n = 1'b1; wa_old = top; wd_old = WD_AZ;
                        if (d_sub == 4'd2) cc[1] <= a_c1;           // FSCALE
                        else if (!a_q[4]) begin
                            // FPREM, FPREM1 of a NaN or an invalid operand: C1 = C2 = 0, C0 and
                            // C3 kept (a real x87)
                            cc[1] <= 1'b0;
                            cc[2] <= 1'b0;
                        end else if (a_q[3]) begin
                            // partial remainder: C2 = 1, C0 = C1 = C3 = 0 (a real x87; the
                            // manual: undefined)
                            cc[2] <= 1'b1;
                            cc[0] <= 1'b0;
                            cc[3] <= 1'b0;
                            cc[1] <= 1'b0;
                        end else begin
                            // complete: C2 = 0; C0 C3 C1 = Q2 Q1 Q0
                            cc[2] <= 1'b0;
                            cc[0] <= a_q[2];
                            cc[3] <= a_q[1];
                            cc[1] <= a_q[0];
                        end
                    end
                end
                state <= s_fin;
            end
            CLS_XCH: begin
                // ST(0) gets ST(i) here, ST(i) gets ST(0) in S_XCH2
                if (e0 || ei) begin
                    flags_n[0] = 1'b1; sf <= 1'b1; cc[1] <= 1'b0;
                    if (im) begin
                        we_n = 1'b1; wa_old = top; wd_old = ei ? WD_INDEF : WD_OPB;
                        em_old[top] = 1'b0; em_old[p_sti] = 1'b0; ck_n = 1'b1; xf_n = 1'b1;
                        state <= S_XCH2;
                    end else state <= s_fin;
                end else begin
                    cc[1] <= 1'b0;
                    we_n = 1'b1; wa_old = top; wd_old = WD_OPB;
                    state <= S_XCH2;
                end
            end
            default: begin // CLS_UNARY
                state <= s_fin;
                if (d_sub == 4'd2) begin
                    // FXAM
                    cc[3] <= fxam_c[2];
                    cc[2] <= fxam_c[1];
                    cc[0] <= fxam_c[0];
                    cc[1] <= st0[79];
                end else if (fault && (d_sub == 4'd8 || d_sub == 4'd9)) begin
                    // FSINCOS, FPTAN: stack underflow or overflow; masked, both results are
                    // the indefinite (the second one pushed)
                    flags_n[0] = 1'b1; sf <= 1'b1; cc[1] <= ovf_f; cc[2] <= 1'b0;
                    if (im) begin
                        we_n = 1'b1; wa_old = top; wd_old = WD_INDEF; em_old[top] = 1'b0; ck_n = 1'b1;
                        op_pick = OP_INDEF;
                        state  <= S_XT3;
                    end
                end else if (d_sub == 4'd10) begin : wb_xtract
                    // FXTRACT: ST(1) = the exponent (in place of ST(0)), push the significand
                    reg stop;
                    if (fault) begin
                        flags_n[0] = 1'b1; sf <= 1'b1; cc[1] <= ovf_f;
                        if (im) begin
                            // both parts are the indefinite
                            we_n = 1'b1; wa_old = top; wd_old = WD_INDEF; em_old[top] = 1'b0; ck_n = 1'b1;
                            op_pick = OP_INDEF;
                            state  <= S_XT3;
                        end
                    end else begin
                        stop = (a_ie && !im) || (a_ze && !zm) || (a_de && !dm);
                        if (a_ie && !im)      flags_n[0] = 1'b1;
                        else if (a_ze && !zm) flags_n[2] = 1'b1;
                        else if (a_de && !dm) flags_n[1] = 1'b1;
                        else                  flags_n = flags | a_flags;
                        cc[1] <= 1'b0;
                        if (!stop) begin
                            op_pick = OP_AZ;                                 // the significand part
                            if (fxam_r[1] && !fxam_r[0]) begin                // (xtcls)
                                // a finite non-zero operand: the exponent as an integer (FILD)
                                a_op    <= A_FROMI;
                                a_cvt   <= 1'b1;
                                a_zx    <= 1'b1;                                   // (cvtin: for the checks alone)
                                a_jx    <= 1'b1;
                                if (sp_brk != 6'd16) mj <= a_zexp;
                                a_pc    <= 2'd3;
                                a_start <= 1'b1;
                                state   <= S_XT2;
                            end else begin
                                // zero: -inf; infinity: +inf; NaN, unsupported: as the significand part
                                we_n = 1'b1; wa_old = top;
                                wd_old = (fxam_r == 3'b100) ? WD_MINF : (fxam_r == 3'b011) ? WD_PINF : WD_AZ;
                                state  <= S_XT3;
                            end
                        end
                    end
                end else if (fault) begin
                    flags_n[0] = 1'b1; sf <= 1'b1; cc[1] <= 1'b0;
                    if (d_sub == 4'd6 || d_sub == 4'd7) cc[2] <= 1'b0;     // FSIN, FCOS
                    if (im) begin we_n = 1'b1; wa_old = top; wd_old = WD_INDEF; em_old[top] = 1'b0; ck_n = 1'b1; end
                end else if (d_sub == 4'd0 || d_sub == 4'd1) begin
                    // FCHS, FABS
                    cc[1] <= 1'b0;
                    we_n = 1'b1; wa_old = top;
                    wd_old = WD_ST0S;
                end else if (d_sub == 4'd3 || d_sub == 4'd4) begin : wb_unary
                    reg stop;
                    stop = (a_ie && !im) || (a_de && !dm);
                    if (a_ie && !im)      flags_n[0] = 1'b1;
                    else if (a_de && !dm) flags_n[1] = 1'b1;
                    else                  flags_n = flags | a_flags;
                    if (stop) cc[1] <= 1'b0;
                    else begin
                        we_n = 1'b1; wa_old = top; wd_old = WD_AZ;
                        cc[1] <= a_c1;
                    end
                end
                // F2XM1, FSIN, FCOS, FSINCOS, FPTAN: not yet done
            end
            endcase
        end
        // synthesis translate_off
        if (((wd_old != WD_NONE) && (wd_old != wd_pick)) || ((ob_old != OB_NONE) && (ob_old != ob_pick)))
            $fatal(1, "P2I WDGO MISMATCH: class %0d sub %0d: the write data from %0d, before %0d; the output buffer from %0d, before %0d",
                   d_cls, d_sub, wd_pick, wd_old, ob_pick, ob_old);
        // synthesis translate_on
        end

        S_XCH2: begin
            we_n = 1'b1; wa_old = p_sti; wd_pick = e0 ? WD_INDEF : WD_ST0;
            state  <= s_fin;
        end

        S_XT2: if (a_done) begin
            // FXTRACT: the exponent part in place of ST(0)
            we_n = 1'b1; wa_old = top; wd_pick = WD_AZ;
            state  <= S_XT3;
        end

        S_XT3: begin
            // FXTRACT: push the significand part
            tp_old = p_m1; pu_n = 1'b1;
            we_n = 1'b1; wa_old = p_m1; wd_pick = WD_OPB; em_old[p_m1] = 1'b0;
            state  <= s_fin;
        end

        S_BCDST: begin
            // FBSTP: magnitude of the integer (bcd_ph = 0), then the range check (bcd_k = 61),
            // then 60 double-dabble steps into obuf[71:0]
            if (!bcd_ph) begin
                // P2i Lab (bcd3, 2026-12-23): opb is the magnitude already (A_TOIU, fpu_arith); this clock stays
                // synthesis translate_off
                if (p2i_opb[63]) op_pick = OP_BCDS;                // 0 - opb
                // synthesis translate_on
                bcd_ph <= 1'b1;
                bcd_k  <= 6'd61;
            end else if (bcd_k == 6'd61) begin
                if (ob_big) begin
                    // 10^18 and more: invalid, the packed decimal indefinite (masked)
                    flags_n[0]  = 1'b1;
                    cc[1]     <= 1'b0;
                    ob_pick = OB_INDEF;
                    st_skip_r <= !im;
                    abort     <= !im;
                    state     <= S_STOUT;
                end else begin
                    flags_n = flags | cvt_fl;
                    ob_pick = OB_ZERO;
                    bcd_k <= 6'd60;
                end
            end else begin
                ob_pick = OB_BCD;
                op_pick = OP_SHL;
                bcd_k      <= bcd_k - 6'd1;
                if (bcd_k == 6'd1) begin
                    ob_pick = OB_BCDL;
                    state       <= S_STOUT;
                end
            end
        end

        S_STOUT: begin
            // send obuf in units (shifted above); then pop (FSTP, FISTP, FBSTP) unless the
            // store stopped, in the cycle the last unit is taken (a cancel first)
            state <= S_STOUT;                                       // (sthold)
            if (xfer_cancel_st && x_more && (sthold_break_sim != 2'd3)) begin          // (poplim)
                st_skip_r <= 1'b0;
                state <= S_IDLE;
            end else if (!x_more || (st_ack && x_last)) begin
                if (!abort && (d_cls == CLS_STORE) && (d_pops != 2'd0)) begin
                    em_old[top] = 1'b1;
                    tp_old = top + 3'd1;                // (pop_s)
                end
                st_skip_r <= 1'b0;
                state <= s_fin;
            end
        end

        S_TAGS: begin
            // read register tcount (ram_ra), its tag one cycle later
            // P2i Lab (tagsh, space only, 2026-12-23): the tags come in register 0 first: shifted in from the top, eight of them behind a first
            // one that no register gave. Check "P2I XBUS" (p2i_tw). +p2i_x87sp_break=20 (a broken version): it does not leave.
            if ((tcount != 4'd8) || (sp_brk != 6'd20)) tw <= { empty[tcount[2:0] - 3'd1] ? 2'b11 : rq_zero ? 2'b01 : { rq_e0 || rq_e1 || !ram_q[63], 1'b0 }, tw[15:2] };       // (zshr)
            // synthesis translate_off
            if (tcount != 4'd0) p2i_tw[(tcount - 4'd1) * 2 +: 2] <= tag_of(ram_q, empty[tcount - 4'd1]);
            // synthesis translate_on
            tcount <= tcount + 4'd1;
            if (tcount == 4'd8) begin
                e_k <= 7'd0;
                e_n <= 3'd0;
                e_r <= 3'd0;
                e_j <= 4'd0;
                e_have  <= 1'b0;
                e_fetch <= 1'b0;
                state <= S_EOUT;
            end
        end

        S_EOUT: begin : eout
            // one image byte per cycle into obuf (ebuf, below); units leave through st_*.
            // A register is read in two cycles (ram_ra = top + e_r, then ram_q into opb).
            // P2i Lab (eoutq): ram_q goes into opb in a clock in which a unit leaves too (it is read again then, the same
            // register: nothing uses opb before e_have). Whether a unit leaves (st_ack: from the CPU's side, behind a taken
            // branch's flush and the limit checks) was the last signal of opb's selection.
            if (!e_have && e_fetch && !e_n[2] && !e_end && (e_k >= env_size) && !(eoutq_break_sim && e_r[0]))
                op_pick = OP_RAMQ;
            if (st_ack && st_valid) begin
                e_n   <= 3'd0;                          // (mcnt: a unit has the four bytes)
            end else if (!e_n[2] && !e_end) begin
                if (e_k < env_size) begin
                    e_n <= e_n + 3'd1;
                    e_k <= e_k + 7'd1;
                end else if (!e_have) begin
                    if (e_fetch) begin                  // (eoutq: opb takes ram_q, above)
                        e_have  <= 1'b1;
                        e_fetch <= 1'b0;
                    end else e_fetch <= 1'b1;
                end else begin
                    e_n <= e_n + 3'd1;
                    e_k <= e_k + 7'd1;
                    if (e_j == 4'd9) begin
                        e_j    <= 4'd0;
                        e_r    <= e_r + 3'd1;
                        e_have <= 1'b0;
                    end else e_j <= e_j + 4'd1;
                end
            end
            if (e_end && (e_n == 3'd0)) begin
                if (d_sub == 4'd7) cw_n = cw | 16'h003F;          // FNSTENV: mask all exceptions
                else begin                                       // FNSAVE: FNINIT
                    cw_n = 16'h037F; flags_n = 6'd0; sf <= 1'b0; cc <= 4'd0; tp_old = 3'd0; em_old = 8'hFF; in_n = 1'b1;
                end
                state <= s_fin;
            end
        end

        S_EIN: begin : ein
            // units into obuf (ebuf, below); one byte per cycle into the architectural registers (the CPU
            // transfers the whole image), the register contents through opb
            reg [7:0] b;
            if (ld_take) begin
                e_n   <= 3'd4;
            end else if (e_n != 3'd0) begin
                b = ein_b;
                e_n   <= e_n - 3'd1;
                e_k   <= e_k + 7'd1;
                if (e_k < env_size) begin
                    // control, status and tag words: the same bytes in every format but
                    // their offsets
                    if (e_k == 7'd0)                          cw_n[7:0]  = (b & 8'h3F) | 8'h40;
                    if (e_k == 7'd1)                          cw_n[15:8] = b & 8'h1F;
                    if (e_k == (i_o32 ? 7'd4 : 7'd2))         begin flags_n = b[5:0]; sf <= b[6]; end
                    if (e_k == (i_o32 ? 7'd5 : 7'd3))         begin cc[2:0] <= b[2:0]; tp_old = b[5:3]; cc[3] <= b[6]; ti_n = 1'b1; end
                    if (e_k == (i_o32 ? 7'd8 : 7'd4)) begin
                        em_old[3:0] = { b[7:6] == 2'b11, b[5:4] == 2'b11, b[3:2] == 2'b11, b[1:0] == 2'b11 };
                        el_n = 1'b1;
                    end
                    if (e_k == (i_o32 ? 7'd9 : 7'd5)) begin
                        em_old[7:4] = { b[7:6] == 2'b11, b[5:4] == 2'b11, b[3:2] == 2'b11, b[1:0] == 2'b11 };
                        eh_n = 1'b1;
                    end
                end else begin
                    // FRSTOR: registers ST(0)..ST(7) of the image (TOP from its status word)
                    wd_b = b; op_pick = OP_BYTE;
                    if (e_j == 4'd9) begin
                        we_n = 1'b1;
                        wa_old = { 5'd0, p_er };
                        wd_b = b; wd_pick = WD_FRS;
                        e_j    <= 4'd0;
                        e_r    <= e_r + 3'd1;
                    end else e_j <= e_j + 4'd1;
                end
            end
            if (e_end) state <= s_fin;
        end

        S_FIN: begin
            // the end of the 486 duration
            if ((d_cls == CLS_CTRL) && (d_sub == 4'd2)) cw_n = (obuf[79:64] & 16'h1F3F) | 16'h0040;   // FLDCW
            if (t_done) state <= S_IDLE;
        end

        default: state <= S_IDLE;
        endcase

        // P2i Lab (wbnum): the write's registers, the top and the marks, from what the state said. A store's pop (pop_s, above) hangs on the
        // CPU's acknowledge, which comes late: it stands last. +p2i_x87sp_break=30, 31 (broken versions): a store does not pop; the written
        // register's mark stays.
        ram_we <= we_n;
        ram_wa <= { 4'd0, wa_t, wa_n };
        top    <= pop_s ? p_st1 : po_n ? (d_pops[1] ? top + 3'd2 : p_st1) : in_n ? 3'd0 : ti_n ? ein_b[5:3] : pu_n ? p_m1 : top;
        for (em_k = 0; em_k < 8; em_k = em_k + 1)
            empty[em_k] <= (pop_s && (top == em_k[2:0])) ||
                           (po_n && (d_cls != CLS_STACK) && ((top == em_k[2:0]) || (d_pops[1] && (p_st1 == em_k[2:0])))) || in_n ||
                           ((el_n && (em_k < 4)) || (eh_n && (em_k >= 4)) ? (ein_b[{ em_k[1:0], 1'b0 } +: 2] == 2'b11) :
                            ((fr_n && (p_sti == em_k[2:0])) ||
                             (empty[em_k] && !((ck_n || (pu_n && (d_cls != CLS_STACK))) && (wa_n == em_k[2:0]) && (sp_brk != 6'd31)) &&
                              !(xf_n && (p_sti == em_k[2:0])))));
        // synthesis translate_off
        p2i_tp <= tp_old; p2i_em <= em_old; p2i_wa <= wa_old;
        // synthesis translate_on

        // The command: in S_IDLE, or (R19) in the last state of an instruction (acc_ok), after that
        // state's work above (its write-back, its next state, which the command's state replaces;
        // where both set a register, the command's assignment below comes last and wins: C1 for a
        // renaming FXCH)
        if (cmd_valid && ((state == S_IDLE) || acc_ok)) begin
            i_fop      <= cmd_fop;
            i_spec     <= cmd_spec || wbhold_break_sim;      // (P2i Lab, wbhold)
            p3s_r      <= p3s_n;
            rmv_ld     <= c_rmv_ld;                          // P2i Lab (regmv)
            rmv_st     <= c_rmv_st;
            d_cls      <= c_cls;
            d_sub      <= c_sub;
            d_mfmt     <= c_mfmt;
            d_dest_sti <= c_dest_sti;
            d_rev      <= c_rev;
            i_ftst_r   <= (c_cls == CLS_CMP) && (c_sub == 4'd2) && (x87pre_break_sim != 3'd1);       // P2i Lab (x87pre)
            e_stm_r    <= (c_mem || (x87pre_break_sim == 3'd4)) && (c_cls == CLS_STORE);             // (stmem)
            e_rr_r     <= (!c_mem || (x87pre_break_sim == 3'd2)) && !((c_cls == CLS_CMP) && (c_sub == 4'd2)) &&
                          ((c_cls == CLS_ARITH) || (c_cls == CLS_CMP));
            e_rv_r     <= c_rev && ((c_cls == CLS_ARITH) || (c_cls == CLS_CMP));
            f80l_r     <= (c_mfmt == MF_F80) && (fmtr_break_sim != 3'd1);                            // P2i Lab (fmtr)
            f80h_r     <= (c_mfmt == MF_F80);
            f64l_r     <= (c_mfmt == MF_F64);
            f64h_r     <= (c_mfmt == MF_F64);
`ifdef P2I_CORE_FAST
            cmem_h_r   <= c_mem;                                                                    // (cmpsrc)
            cmem_l_r   <= c_mem && (cmpsrc_break_sim != 2'd1);
`endif
            f64t_r     <= (c_mfmt == MF_F64);
            f64s_r     <= (c_mfmt == MF_F64) && (fmtr_break_sim != 3'd2);
            fi16_r     <= (c_mfmt == MF_I16) && (fmtr_break_sim != 3'd4);
            fden_r     <= (c_mfmt == MF_F32) || (c_mfmt == MF_F64);
            d_cmp_r    <= (c_cls == CLS_CMP) && (fmtr_break_sim != 3'd3);
            d_pops     <= c_pops;
            x_tail     <= c_tail && (sp_brk != 6'd33);       // (mcnt)
            // synthesis translate_off
            p2i_byt    <= c_bytes;
            // synthesis translate_on
            cvt_fl     <= 6'd0;
            fault      <= 1'b0;
            abort      <= 1'b0;
            st_ex      <= 1'b0;
            st_c1      <= 1'b0;
            st_pe      <= 1'b0;
            st_skip_r  <= 1'b0;
            // 486 duration (adjusted later for the operands: notes 1, 2, 7, FPREM)
            t_on       <= (t_rate != 17'd0);
            t_acc      <= t_start[15:0];
            t_half     <= t_start[25:16];
            t_take     <= c_take;
            t_take_v   <= (t_rate != 17'd0);
            t_rel      <= 1'b0;
            t_dur      <= c_dur[9:0] + { 6'd0, cmd_extra, 1'b0 };
            t_extra    <= { cmd_extra, 1'b0 };
            t_conc     <= c_dur[17:10];
            // M2: t_dur - t_conc - 0 / 1 / 2
            t_need0    <= $signed({ 2'd0, c_dur[9:0] }) + $signed({ 8'd0, cmd_extra, 1'b0 }) -
                          $signed({ 4'd0, c_dur[17:10] });
            t_need1    <= $signed({ 2'd0, c_dur[9:0] }) + $signed({ 8'd0, cmd_extra, 1'b0 }) -
                          $signed({ 4'd0, c_dur[17:10] }) - 12'sd1;
            t_need2    <= $signed({ 2'd0, c_dur[9:0] }) + $signed({ 8'd0, cmd_extra, 1'b0 }) -
                          $signed({ 4'd0, c_dur[17:10] }) - 12'sd2;
            es_hold    <= es_live;
            xabs_r     <= 1'b0;                              // P2i Lab (xabs)
            aborted_r  <= 1'b0;
            // R14-lite: FXTRACT's and the microcode's conversion inputs off (S_CVT starts
            // fpu_arith on cvt_in in its own cycle)
            a_zx       <= 1'b0;
            a_jx       <= 1'b0;
            // ram_ra = top (R19: top_c): ST(0) is ready in the next state (S_RD0W, S_FCVT),
            // forwarded when the instruction before writes it in this cycle (fwd_hit; R19: fwd2 for
            // a write issued in this cycle)
            if (c_xren) begin
                // R10: FXCH by renaming (register file header); C1 = 0 as in S_WB; S_FIN ends
                // it in the next cycle (no 486 duration here)
                rmap <= xch_new;                                  // (xchtwo)
                cc[1] <= 1'b0;
                state <= S_FIN;
            end else
                state <= c_opnd ? c_go_ld : c_go;
            ld_first <= (c_go == S_LDIN);
        end else if (cmd_valid && xabs_ok) begin
            // P2i Lab (xabs): an FXCH beside the arithmetic instruction that runs (above): the exchange of the map, the
            // new number of the result's register, the pointers of the last instruction; nothing else changes
            rmap     <= xch_new;                                  // (xchtwo)
            xabs_r   <= 1'b1;
            xabs_dst <= xabs_nd;
        end
        // synthesis translate_off
        // P2I EOUTQ: the register of the image in opb against the former load (only in a clock in which no unit leaves)
        if ((state == S_EOUT) && !(st_ack && st_valid) && (e_n < 3'd4) && (e_k < p2i_byt) && (e_k >= env_size)) begin
            if (!e_have && e_fetch) p2i_eoutq_ref <= ram_q;
            if (e_have && (e_j == 4'd0)) p2i_eoutq_n <= p2i_eoutq_n + 1;
            if (e_have && (opb[7:0] !== p2i_eoutq_ref[e_j * 8 +: 8]))        // (opsh: a byte at a time from the bottom)
                $fatal(1, "P2I EOUTQ MISMATCH: byte %0d of register %0d of the image is %02x, of %020x", e_j, e_r, opb[7:0], p2i_eoutq_ref);
        end
        // synthesis translate_on
        // synthesis translate_off
        // P2I XBUS: opb, obuf, the image's bytes and ram_wd as they were written before the data buses (below), by the picks above, which
        // serve this alone: the reference of the checks behind the state machine
        case (op_pick)
        OP_FCV:   p2i_opb <= p2i_fcv[79:0];
        OP_ZERO:  p2i_opb <= 80'd0;
        OP_BCDS:  p2i_opb[63:0] <= p2i_bsum;
        OP_NZERO: p2i_opb <= { 1'b1, 79'd0 };
        OP_AZ:    p2i_opb <= p2i_az;
        OP_RAMQ:  p2i_opb <= ram_q;
        OP_INDEF: p2i_opb <= INDEF;
        OP_SHL:   p2i_opb[59:0] <= { p2i_opb[58:0], 1'b0 };
        OP_BYTE:  p2i_opb[e_j * 8 +: 8] <= p2i_ebuf[7:0];
        default: ;
        endcase
        if (rst_n && (op_pick == OP_AZ) && (state == S_CVTW) && a_early)
            $fatal(1, "P2I KZOPB MISMATCH: a converted operand comes as an early result");
        if (state == S_EOUT) begin
            if (st_ack && st_valid) p2i_ebuf <= p2i_ebuf >> { p2i_ub, 3'b000 };
            else if ((e_n < 3'd4) && (e_k < p2i_byt)) begin
                if (e_k < env_size) p2i_ebuf[e_n * 8 +: 8] <= p2i_env(e_k);
                else if (e_have)    p2i_ebuf[e_n * 8 +: 8] <= p2i_opb[e_j * 8 +: 8];
            end
        end else if (state == S_EIN) begin
            if (ld_take)          p2i_ebuf <= ld_data;
            else if (e_n != 3'd0) p2i_ebuf <= p2i_ebuf >> 8;
        end
        case (ob_pick)
        OB_SHIFT: p2i_obuf <= p2i_u4 ? { ld_data, p2i_obuf[79:32] } : { ld_data[15:0], p2i_obuf[79:16] };
        OB_CMD:   p2i_obuf <= cmd_opnd;
        OB_CW:    p2i_obuf <= { 64'd0, cw };
        OB_SW:    p2i_obuf <= { 64'd0, sw };
        OB_STX:   p2i_obuf <= fistx_st ? { 48'd0, p2i_sti[31:0] } :                            // (P2i Lab, fistx)
                              st_r_ok ? { 48'd0, p2i_str[31:0] } : { 16'd0, st_x[63:0] };      // (R29: rounded)
        OB_INDM:  p2i_obuf <= indef_of(d_mfmt);
        OB_ST0:   p2i_obuf <= st0;
        OB_INDEF: p2i_obuf <= INDEF;
        OB_AZ:    p2i_obuf <= p2i_az;
        OB_ZERO:  p2i_obuf <= 80'd0;
        OB_BCD:   p2i_obuf[71:0] <= { p2i_adj[70:0], p2i_opb[59] };
        OB_BCDL:  p2i_obuf <= { bcd_neg, 7'd0, p2i_adj[70:0], p2i_opb[59] };
        default: ;
        endcase
        p2i_nzw_r <= (wd_pick == WD_AZ) && !sp_dn;                               // P2i Lab (npk)
        p2i_nzb_r <= a_busy && !a_early;
        if (rst_n && (state == S_MCW) && a_done && a_busy && !a_early) $fatal(1, "P2I NPK MISMATCH: fpu_core reads a result while the unit works");
        // M5: this cycle's register write data (see WD_NONE)
        case (wd_pick)
        WD_INDEF: p2i_wd <= INDEF;
        WD_NZERO: p2i_wd <= { 1'b1, 79'd0 };
        WD_MINF:  p2i_wd <= { 16'hFFFF, 64'h8000000000000000 };
        WD_PINF:  p2i_wd <= { 16'h7FFF, 64'h8000000000000000 };
        WD_AZ:    p2i_wd <= sp_dn ? { sp_z, 40'd0 } : p2i_az;                // (P2i Lab, sp24)
        WD_RAMQ:  p2i_wd <= ram_q;
        WD_OPB:   p2i_wd <= p2i_opb;
        WD_ST0:   p2i_wd <= st0;
        WD_ST0S:  p2i_wd <= { wd_sgn, st0[78:0] };
        WD_FLD:   p2i_wd <= (d_mfmt == MF_F80) ? p2i_obuf : f_i ? fi_q : p2i_fcv[79:0];
        WD_KONST: p2i_wd <= konst(d_sub[2:0], rcf);
        WD_FRS:   p2i_wd <= { p2i_ebuf[7:0], p2i_opb[71:0] };
`ifdef P2I_CORE_FAST
        WD_RAMQ2: p2i_wd <= ram_q2;                                      // P2i Lab (regmv)
`endif
        default: ;
        endcase
        // synthesis translate_on
    end
    // P2i Lab (esreg): the flags and the control word as this clock leaves them, and what follows from them
    flags     <= fl_keep ? flags : flags_n;                                  // (esgo)
    cw        <= cw_n;
    es_live_r <= fl_keep ? es_live_r : |(flags_n & ~((esreg_break_sim == 2'd1) ? cw[5:0] : cw_n[5:0]));
    // synthesis translate_off
    // P2I ESGO: in a clock in which a store waits for its check the flags stay, as by the former way
    p2i_eg_f = p2i_eg_g ? flags : flags_n;
    if (rst_n) begin
        if (p2i_eg_g && (cw_n !== cw)) $fatal(1, "P2I ESGO MISMATCH: the control word changes while a store waits for its check");
        if ((fl_keep ? flags : flags_n) !== p2i_eg_f)
            $fatal(1, "P2I ESGO MISMATCH: the flags %b, before %b (state %0d)", fl_keep ? flags : flags_n, p2i_eg_f, state);
        p2i_eg_n[0] <= p2i_eg_n[0] + p2i_eg_g;
        p2i_eg_n[1] <= p2i_eg_n[1] + (p2i_eg_g && (flags_n != flags));
        p2i_eg_n[2] <= p2i_eg_n[2] + (i_spec && spec_go && (flags_n != flags));
    end
    // synthesis translate_on
    cw_msk_r  <= (esreg_break_sim == 2'd2) ? (&cw_n[4:0]) : (&cw_n[5:0]);
end

//------------------------------------------------------------------------------ the data buses
// P2i Lab (busv, busl, ebuf, opsh, space only, 2026-12-23): ram_wd, opb and obuf had 13, 9 and 12 sources of 80 bits, picked in every branch of the
// state machine (M5, M6). Here the state and the class choose, from registers, among buses that are shared:
//   bus_v  fpu_arith's result (held or early), the register file's word (port 1), or the indefinite;
//   bus_l  (above) the other operand: from memory, ST(i) of port 2, opb;
//   sq     one adder for a store's image that S_RD0W makes from ST(0) itself: an m32's fraction with its increment, FIST's integer.
// A register is loaded in more clocks than before, always in ones in which nobody reads it before it is loaded again: ram_wd is read in the
// clock behind ram_we alone; opb takes the next load before anything looks at it; obuf holds nothing between instructions, so that it
// follows the operand that a command can bring (cmd_opnd) in every state that a command can be taken in, taken or not.
//   ebuf   an environment's image goes through obuf's low double word and an image's units through its top one (e_buf, 32 registers, gone);
//   opsh   FNSAVE's and FRSTOR's register bytes shift through opb, the first one lowest, instead of an address of ten.
// (Gone: the word of FNSTCW / FNSTSW m16, which x87_control drains and answers from its own copy; opb's zero for FTST, whose operand x1 is 0.)
// Check "P2I XBUS": at every use, the former registers (p2i_obuf, p2i_opb, p2i_ebuf, p2i_wd). +p2i_x87sp_break=N (broken versions for it): 22, FXCH of an
// empty ST(i) takes opb; 23, a store's indefinite value is not loaded at a fault; 24, an image's byte order; 25, FRSTOR's top byte; 26, obuf
// follows cmd_opnd while a denormal waits for its conversion; 27, FIST's complement not incremented; 28, an m80's last unit moves the others;
// 38, a signaling NaN that FLD loads stays signaling.
wire        opw_wb = (state == S_OPW) || (state == S_WB);
wire        st_mem = (d_cls == CLS_STORE) && i_mem;
wire        ld_bad = !empty[p_m1] || (!i_mem && (d_cls == CLS_LOAD) && empty[p_sti]);      // a push onto ST(7) in use, FLD of an empty ST(i)
wire        bv_ind = (state == S_FCVT) || ((state == S_CVTW) && (d_cls == CLS_LOAD) && !empty[p_m1]) || (state == S_XCH2) || (state == S_XT3) ||
                     (state == S_BCDST) || (opw_wb && (fault || (d_cls == CLS_LOAD) || (d_cls == CLS_CONST) || (d_cls == CLS_XCH)));
wire        bv_rq  = (state == S_RD0W) || (state == S_RDIW) || (state == S_MCB) || (state == S_MCE2) || (state == S_MCE3) || (state == S_EOUT);
reg  [79:0] bus_v;
always @(*)
    case ({ bv_ind || bv_rq, bv_ind || a_early })
    2'd0:    bus_v = a_z_r;
    2'd1:    bus_v = a_zn;
    2'd2:    bus_v = ram_q;
    default: bus_v = INDEF;
    endcase

// the register file's write data
wire        wd_l   = ((state == S_FCVT) && empty[p_m1] && !f_i) || ((state == S_RD0W) && rmv_ld) || ((state == S_XT3) && !fault) || (state == S_EIN) ||
                     (opw_wb && (((d_cls == CLS_LOAD) && !ld_bad) || ((d_cls == CLS_XCH) && (!ei || (sp_brk == 6'd22)))));
wire        wd_s   = (state == S_MCX) || ((state == S_XCH2) && !e0) ||
                     (opw_wb && !fault && ((d_cls == CLS_STORE) || ((d_cls == CLS_UNARY) && (d_sub[3:1] == 3'd0))));
`ifdef P2I_CORE_FAST
wire        wd_k   = ((state == S_FCVT) && empty[p_m1] && f_i) || (opw_wb && (((d_cls == CLS_CONST) && !ld_bad) || ((d_cls == CLS_ARITH) && sp_dn)));
wire [79:0] wd_kv  = (state == S_FCVT) ? fi_q : d_cls[2] ? konst(d_sub[2:0], rcf) : { sp_z, 40'd0 };       // d_cls[2]: CLS_CONST, not CLS_ARITH
`else
wire        wd_k   = opw_wb && (d_cls == CLS_CONST) && !ld_bad;
wire [79:0] wd_kv  = konst(d_sub[2:0], rcf);
`endif
// the sign of ST(0) as it is written: U_MOV's, FCHS's, FABS's, or its own
wire        mov_s  = (u_imm[3] && !mnegf) ? st0[79] : (u_imm[2:0] == 3'd1) ? !st0[79] : (u_imm[2:0] == 3'd2) ? 1'b0 :
                     (u_imm[2:0] == 3'd4) ? opb[79] ^ u_imm[4] : st0[79];
wire        wd_sg  = m5_break_sim ? st0[79] : (state == S_MCX) ? mov_s : (opw_wb && (d_cls == CLS_UNARY)) ? (!d_sub[0] && !st0[79]) : st0[79];
// FBLD of a negative zero: -0. FXTRACT's exponent of a zero: -infinity (its other part is that zero); of an infinity: +infinity
wire        wd_nz  = (state == S_CVTW) && (d_mfmt == MF_BCD) && bcd_neg && !a_z_r[63] && (r21_break_sim != 3'd2);
wire        wd_xt  = opw_wb && (d_cls == CLS_UNARY) && (d_sub == 4'd10) && !fault;
wire        wd_mi  = wd_xt && (fxam_r == 3'b100);                      // (xtcls)
wire        wd_pi  = wd_xt && (fxam_r == 3'b011);
wire        wd_qt  = (state == S_FCVT) && f_cv[80] && (d_mfmt != MF_F80) && (sp_brk != 6'd38);     // FLD m32 / m64 of a signaling NaN: quiet
wire [7:0]  ein_b  = (e_n[1:0] == 2'd0) ? obuf[55:48] : (e_n[1:0] == 2'd3) ? obuf[63:56] : (e_n[1:0] == 2'd2) ? obuf[71:64] : obuf[79:72];
always @(posedge clk)
    case ({ wd_s || wd_k, wd_l || wd_k })
    2'd0:    ram_wd <= { (bus_v[79] && !wd_pi) || wd_mi || wd_nz, bus_v[78:63] | {16{wd_mi}}, bus_v[62:0] };
    2'd1:    ram_wd <= { ((state == S_EIN) && (sp_brk != 6'd25)) ? ein_b : bus_l[79:72], bus_l[71:63], bus_l[62] || wd_qt, bus_l[61:0] };
    2'd2:    ram_wd <= { wd_sg, st0[78:0] };
    default: ram_wd <= wd_kv;
    endcase

// opb: ST(i), the microcode's second operand, the converted memory operand, FXTRACT's significand, FBSTP's integer (bus_v); FBLD's integer, FBSTP's
// next bit (bcd_sum); an image's register, a byte at a time
wire        op_su  = (state == S_BCDLD) || (state == S_BCDST);
wire        op_sh  = (state == S_EIN) || ((state == S_EOUT) && e_have);
wire        op_ce  = (state == S_CVT) || (state == S_CVTW) || (((state == S_RDIW) || (state == S_MCB)) && (m6_break_sim != 2'd2)) || opw_wb ||
                     ((state == S_BCDLD) && bcd_ph) || ((state == S_BCDST) && bcd_ph && (bcd_k != 6'd61)) || ((state == S_EIN) && (e_n != 3'd0)) ||
                     ((state == S_EOUT) && (e_have ? !e_n[2] : !(eoutq_break_sim && e_r[0])));
always @(posedge clk)
    if (op_ce) begin
        if (state == S_CVT) opb <= 80'd0;                                                        // FBLD starts from 0
        else begin
            opb[79:72] <= bus_v[79:72];
            opb[71:64] <= (state == S_EIN) ? ein_b : op_sh ? opb[79:72] : bus_v[71:64];
            opb[63:0]  <= op_sh ? opb[71:8] : op_su ? bcd_sum : bus_v[63:0];
        end
        // synthesis translate_off
        if (r21_off_sim && (state == S_CVTW) && (d_mfmt == MF_BCD) && bcd_neg && !a_z_r[63]) opb[79] <= 1'b1;      // (+p2i_r21_off: FBLD's -0)
        // synthesis translate_on
    end
`ifdef P2I_CORE_FAST
// P2i Lab (kzopb): the count of its zero chunks, with it, for the two loads that a multiplication can come behind
always @(posedge clk)
    if ((state == S_CVTW) && (kzopb_break_sim != 2'd2)) kz_opb_r <= kz(a_z_r[47:0]);
    else if (((state == S_RDIW) || (state == S_MCB)) && (m6_break_sim != 2'd2) && (kzopb_break_sim != 2'd1)) kz_opb_r <= kz_q;
`endif

// obuf: a store's image. Its low double word is im_lo, a result's (bus_v), or sq, ST(0)'s own (S_RD0W), the other one 0: one adder makes an m32's
// fraction with its increment (R29; 0 for an exact value) and FIST's integer (fistx), for a negative one its complement and 1. fpu_arith's
// result stays out of that adder: it comes from a rounding adder already. The exponent's high bit of an m64 is bit 14 of ST(0)'s (S_RD0W:
// fst_x) and the format's own bit of a result's (zone: fpu_arith gives its results in one form; it had the memory's two in its result and
// in its early one). An indefinite comes from bus_v's: a bit of its own for the integers.
// FIST's way (shift, sticky bits, RC, adder) is the longest one here and has no gate more than before: RC and the sign decide the adder's carry in
// one gate (sq_c), and sq, 0 but for a store's S_RD0W, joins im_lo (0 but for an image) and the other sources in obuf's last gate.
// +p2i_x87sp_break=12, 40, 41 (broken versions for "P2I XBUS", "P2I XSTQ"): that bit is always ST(0)'s; an m32's increment is lost; a tie goes up.
wire        sq_f   = (d_mfmt == MF_F32);
wire        sq_0   = (state == S_RD0W);
wire        sq_i   = sq_0 && st_mem && st_int32;                          // FIST's integer
wire        sq_r   = sq_0 && st_mem && sq_f;                              // an m32 of ST(0) itself
wire        ob_dd  = (state == S_BCDST) && bcd_ph;                        // FBSTP's next digits
wire        ob_st  = (st_mem && (opw_wb || sq_0)) || ((state == S_BCDST) && !bcd_ph);         // an image
wire        im_h   = sq_0 || (sp_brk == 6'd12);
wire        im_64  = (d_mfmt == MF_F64);
wire        im_b   = (d_mfmt == MF_BCD);                                  // (FBSTP: read behind an invalid operation only)
reg  [31:0] im_lo;
always @(*)
    case ({ !ob_st || sq_i || sq_f, !ob_st || sq_i || sq_r || im_64 })
    2'd0:    im_lo = { bus_v[31] || (fault && (d_mfmt == MF_I32)), bus_v[30:16], bus_v[15] || (fault && (d_mfmt == MF_I16)), bus_v[14:0] };
    2'd1:    im_lo = bus_v[42:11];
    2'd2:    im_lo = { bus_v[79], (sp_brk == 6'd12) ? bus_v[78] : bus_v[71], bus_v[70:64], bus_v[62:40] };
    default: im_lo = 32'd0;
    endcase
`ifdef P2I_CORE_FAST
// the carry: the integer's increment, or 1 less it for a negative one: the guard bit (st_i[36]) and, for the nearest one, the sticky bit (st_i[35]) or
// the last place (st_i[0]); for the mode that rounds this sign away from zero, the guard or the sticky bit
wire        sq_n   = sq_i && (cw[11:10] == 2'd0);
wire        sq_d   = sq_i && (cw[11:10] == (ram_q[79] ? 2'd1 : 2'd2));
wire        sq_c   = (sq_i && ram_q[79] && (sp_brk != 6'd27)) ^
                     ((sq_n && st_i[36] && (st_i[35] || st_i[0] || (sp_brk == 6'd41))) || (sq_d && (st_i[36] || st_i[35])));
wire        sq_u   = sq_r && st_r[0] && (sp_brk != 6'd40);                // an m32's increment
`else
wire        sq_c   = 1'b0;                                                // (the 486 core stores an exact m32 alone from S_RD0W)
wire        sq_u   = 1'b0;
`endif
wire [31:0] sq     = ((({ 1'b0, st_i[30:0] } ^ {32{ram_q[79]}}) & {32{sq_i}}) | { 31'd0, sq_u }) +
                     ({ ram_q[79:78], ram_q[70:64], ram_q[62:40] } & {32{sq_r}}) + { 31'd0, sq_c };

// obuf takes an image or FBSTP's next digits (ob_im); a unit (ob_sh: the units of an operand go in at the top, the older ones 32 bits down; the first
// eight bytes of an m80 or a BCD operand 16 bits lower, where its last two do not move them: ldpl); an image's byte (S_EOUT); else cmd_opnd
wire        ob_im  = ob_st || ob_dd;
wire        ob_sh  = (state == S_LDIN) || (state == S_EIN) || (state == S_STOUT);
wire        ob_80  = (state == S_LDIN) && ((d_mfmt == MF_F80) || im_b);
wire        ob_2   = (state == S_LDIN) && !unit4 && (sp_brk != 6'd28);
wire        ob_ce  = (state == S_IDLE) || (state == S_CVTW) || sq_0 || ((state == S_FIN) && (d_cls != CLS_CTRL)) ||
                     (((state == S_LDIN) || (state == S_EIN)) && ld_take) || ((state == S_STOUT) && st_ack) ||
                     ((state == S_FCVT) && (d_cls == CLS_LOAD) && (((d_mfmt == MF_F80) || f_i || !f_cv[81]) || (sp_brk == 6'd26))) ||
                     (opw_wb && (!st_mem || (fault && (sp_brk != 6'd23)) || !(st_ex || (d_mfmt == MF_F80)))) ||
                     ((state == S_BCDST) && !(bcd_ph && (bcd_k == 6'd61) && ob_big)) ||
                     ((state == S_EOUT) && !e_n[2] && ((e_k < env_size) || e_have));
wire [7:0]  eo_b   = (e_k < env_size) ? env_b : opb[7:0];
wire [79:32] img;
assign img[79:64] = ob_dd ? { bcd_neg, 7'd0, bcd_adj[70:63] } : bus_v[79:64] | {16{im_b}};
assign img[63:32] = ob_dd ? bcd_adj[62:31] :
                    im_64 ? { bus_v[79], im_h ? bus_v[78] : bus_v[74], bus_v[73:64], bus_v[62:43] } :
                            { bus_v[63] || im_b, (bus_v[62] && !(fault && (d_mfmt == MF_I64))) || im_b, bus_v[61:32] };
reg  [31:0] ob_e;                                                         // the low double word but for an image: all of it early
always @(*)
    case ({ ob_dd || ob_sh, ob_dd || (state == S_EOUT) })
    2'd0:    ob_e = cmd_opnd[31:0];
    2'd1:    ob_e = (sp_brk == 6'd24) ? { obuf[23:0], eo_b } : { eo_b, obuf[31:8] };
    2'd2:    ob_e = obuf[63:32];
    default: ob_e = { bcd_adj[30:0], opb[59] };
    endcase
always @(posedge clk)
    if (ob_ce && !((m6_break_sim == 2'd1) && !ob_im && !ob_sh && (state != S_EOUT))) begin
        obuf[79:64] <= ob_im ? img[79:64] : ob_sh ? (unit4 ? ld_data[31:16] : ld_data[15:0]) : cmd_opnd[79:64];
        if (!ob_2) begin
            obuf[63:48] <= ob_im ? img[63:48] : ob_sh ? (ob_80 ? ld_data[31:16] : ld_data[15:0]) : cmd_opnd[63:48];
            obuf[47:32] <= ob_im ? img[47:32] : ob_sh ? (ob_80 ? ld_data[15:0] : obuf[79:64])    : cmd_opnd[47:32];
            obuf[31:0]  <= im_lo | sq | (ob_e & {32{!ob_st}});            // (sq)
        end
        if (ob_dd && (bcd_k == 6'd61)) obuf <= 80'd0;
    end

// synthesis translate_off
// P2I XBUS: what the registers give at every use, against the former ones
wire [31:0] p2i_xb_s = (state == S_EOUT) ? p2i_ebuf : p2i_obuf[31:0];
wire [31:0] p2i_xb_m = ((state == S_EOUT) && (p2i_off < 7'd12)) ? 32'h0000FFFF : ((state == S_EOUT) && (p2i_off < 7'd28)) ? 32'd0 :          // (x87_control's own)
                       ((state == S_STOUT) && (d_cls == CLS_CTRL)) ? 32'd0 : 32'hFFFFFFFF;                                               // (FNSTCW, FNSTSW: drained)
wire [79:0] p2i_xb_o = ((d_mfmt == MF_F32) || (d_mfmt == MF_I32)) ? { 32'hFFFFFFFF, 48'd0 } : (d_mfmt == MF_I16) ? { 16'hFFFF, 64'd0 } :
                       ((d_mfmt == MF_F64) || (d_mfmt == MF_I64)) ? { 64'hFFFFFFFFFFFFFFFF, 16'd0 } : {80{1'b1}};                          // an operand's place
longint     p2i_xb_n = 0, p2i_xb_u = 0, p2i_xb_e = 0;
always @(posedge clk)
    if (rst_n && !p2i_xr_off) begin
        if (ram_we && (ram_wd !== p2i_wd))
            $fatal(1, "P2I XBUS MISMATCH: register %02x takes %h, before %h (class %0d.%0d)", ram_wa, ram_wd, p2i_wd, d_cls, d_sub);
        if (st_valid && ((st_data ^ p2i_xb_s) & p2i_xb_m) !== 32'd0)
            $fatal(1, "P2I XBUS MISMATCH: a store's unit at %0d is %h, before %h (class %0d.%0d format %0d)", p2i_off, st_data, p2i_xb_s, d_cls, d_sub, d_mfmt);
        if ((state == S_FIN) && (d_cls == CLS_CTRL) && (d_sub == 4'd2) && (obuf[79:64] !== p2i_obuf[79:64]))
            $fatal(1, "P2I XBUS MISMATCH: FLDCW loads %h, before %h", obuf[79:64], p2i_obuf[79:64]);
        if ((state == S_EIN) && !ld_take && (e_n != 3'd0) && (ein_b !== p2i_ebuf[7:0]))
            $fatal(1, "P2I XBUS MISMATCH: byte %0d of an image is %h, before %h", e_k, ein_b, p2i_ebuf[7:0]);
        if (((state == S_BCDST) && bcd_ph && ((bcd_k == 6'd61) ? (opb[63:0] !== p2i_opb[63:0]) : ({ opb[59:0], obuf[71:0] } !== { p2i_opb[59:0], p2i_obuf[71:0] }))) ||
            ((state == S_BCDLD) && !bcd_ph && (opb[63:0] !== p2i_opb[63:0])))
            $fatal(1, "P2I XBUS MISMATCH: the decimal conversion at digit or bit %0d: %h %h, before %h %h", bcd_k, opb, obuf, p2i_opb, p2i_obuf);
        if (((state == S_FCVT) || (state == S_CVT) || (state == S_BCDLD)) && (((obuf ^ p2i_obuf) & p2i_xb_o) !== 80'd0))
            $fatal(1, "P2I XBUS MISMATCH: a memory operand of format %0d is %h, before %h", d_mfmt, obuf, p2i_obuf);
        if (((d_cls == CLS_CMP) || (d_cls == CLS_ARITH)) && (state == S_FCVT) && (bus_l !== p2i_fcv[79:0]))
            $fatal(1, "P2I XBUS MISMATCH: the operand from memory is %h, before %h", bus_l, p2i_fcv[79:0]);
        if (a_early && (bv_rq || ((state == S_MCW) && ((u_op == A_CMP) || (u_op == A_TOI16))) || (opw_wb && (d_cls == CLS_CMP))))
            $fatal(1, "P2I XBUS MISMATCH: an early result in state %0d", state);
        if (ram_we) p2i_xb_n <= p2i_xb_n + 1;
        if (st_valid) p2i_xb_u <= p2i_xb_u + 1;
        if ((state == S_EIN) && !ld_take && (e_n != 3'd0)) p2i_xb_e <= p2i_xb_e + 1;
    end
`ifdef P2I_CORE_FAST
always @(posedge clk)
    if (rst_n && ((d_cls == CLS_CMP) || (d_cls == CLS_ARITH)) && (state == S_RD0W) && e_rr_f && (x0sel_break_sim != 2'd1) && (fcx_b !== ram_q2))
        $fatal(1, "P2I XBUS MISMATCH: ST(i) of a compare is %h, before %h", fcx_b, ram_q2);
`endif
final if (p2i_xb_n != 0) $display("[fpu_core] xbus coverage: %0d register writes, %0d units out, %0d bytes of an image in", p2i_xb_n, p2i_xb_u, p2i_xb_e);
// P2I XSTQ: the image of a store made in S_RD0W, by the former two adders and the former mask of the bits that leave
wire [31:0] p2i_str = { ram_q[79], ram_q[78], ram_q[70:64], ram_q[62:40] + { 22'd0, st_r[0] } };
wire [31:0] p2i_sti = ({ 1'b0, st_i[30:0] } ^ {32{ram_q[79]}}) + { 31'd0, ram_q[79] ^ st_i[31] };
wire [4:0]  p2i_ssh = 5'd29 - ram_q[68:64];
wire        p2i_slo = ((ram_q[63:32] & ~(32'hFFFFFFFF << p2i_ssh)) != 32'd0) || (ram_q[31:0] != 32'd0);
wire [31:0] p2i_sy  = ram_q[63:32] >> p2i_ssh;
wire        p2i_sti_t = !ram_q[78] && (ram_q[77:65] != 13'h1FFF);
always @(posedge clk)
    if (rst_n && (state == S_RD0W) && st_mem && fistx_st && st_i_ok && !p2i_sti_t && ((st_i[32] !== (p2i_sy[0] || p2i_slo)) || (st_i[30:0] !== p2i_sy[31:1])))
        $fatal(1, "P2I XSTQ MISMATCH: FIST of %h: %b %h, before %b %h", ram_q, st_i[32], st_i[30:0], p2i_sy[0] || p2i_slo, p2i_sy[31:1]);
longint     p2i_sq_n = 0, p2i_sq_i = 0, p2i_sq_r = 0;
always @(posedge clk)
    if (rst_n) begin                     // ...and the image itself, in every clock: FIST's, an m32's, or nothing
        if ((sq_i ? st_i_ok : sq_r ? (st_x_ok || st_r_ok) : 1'b1) && (sq !== (sq_i ? p2i_sti : sq_r ? p2i_str : 32'd0)))
            $fatal(1, "P2I XSTQ MISMATCH: the image of %h is %h, before %h %h (state %0d format %0d RC %0d)", ram_q, sq, p2i_sti, p2i_str, state, d_mfmt, cw[11:10]);
        if (ob_ce && ob_st && (im_lo != 32'd0) && (sq != 32'd0)) $fatal(1, "P2I XSTQ MISMATCH: two images, %h and %h", im_lo, sq);
        if (sq_i && st_i_ok) begin p2i_sq_n <= p2i_sq_n + 1; if (st_i[31]) p2i_sq_i <= p2i_sq_i + 1; end
        if (sq_r && st_r_ok) p2i_sq_r <= p2i_sq_r + 1;
    end
final if (p2i_sq_n != 0) $display("[fpu_core] xstq coverage: %0d integers stored from S_RD0W, %0d of them rounded up; %0d m32 rounded there", p2i_sq_n, p2i_sq_i, p2i_sq_r);
// P2I NPK (npk, fpu_arith): a register never takes its result while it works (the register holds something else then)
always @(posedge clk)
    if (rst_n && ram_we && p2i_nzw_r && p2i_nzb_r) $fatal(1, "P2I NPK MISMATCH: a register takes the result of fpu_arith while the unit works");
// synthesis translate_on
// P2i Lab: the four short paths checked against another way to the same result (simulation). A line P2I X8-CHECK otherwise.
`ifdef P2I_CORE_FAST
// synthesis translate_off
integer x8_bad = 0, x8_fild = 0, x8_fist = 0, x8_fistn = 0, x8_ld = 0, x8_st = 0, x8_cmp = 0, x8_cmpn = 0;
reg [127:0]        x8_w;
reg signed [63:0]  x8_t, x8_r;
reg [63:0]         x8_h, x8_f;
integer            x8_e;
reg signed [80:0]  x8_a, x8_b;               // two plain numbers in the order of their values
always @(posedge clk) if (rst_n) begin
    if ((state == S_FCVT) && (d_cls == CLS_LOAD) && f_i) begin
        x8_fild = x8_fild + 1;
        // the pushed value as an integer again
        x8_w = { 64'd0, f_ld[63:0] } >> (15'h403E - f_ld[78:64]);
        x8_t = f_ld[79] ? -$signed(x8_w[63:0]) : $signed(x8_w[63:0]);
        if ((f_ld[78:0] == 79'd0) ? (fi_v != 32'd0) : (!f_ld[63] || (x8_t != {{32{fi_v[31]}}, fi_v}) ||
                                                        (f_ld[63:0] != ({ x8_w[63:0] } << (15'h403E - f_ld[78:64]))))) begin
            x8_bad = x8_bad + 1;
            if (x8_bad <= 5) $display("P2I X8-CHECK t=%0t: FILD %h gives %h", $time, fi_v, f_ld);
        end
    end
    if ((state == S_RD0W) && (d_cls == CLS_STORE) && i_mem && fistx_st && !empty[top]) begin
        if (st_i_ok) begin
            x8_fist = x8_fist + 1;
            // the magnitude as a fixed-point number with 64 fraction bits
            x8_e = (ram_q[78:64] == 15'd0) ? 1000 : 63 - (ram_q[78:64] - 15'h3FFF);
            x8_w = (x8_e > 127) ? ((ram_q[63:0] != 64'd0) ? 128'd1 : 128'd0) : ({ ram_q[63:0], 64'd0 } >> x8_e);
            if ((x8_e > 64) && (x8_e <= 127) && (ram_q[63:0] != 64'd0)) x8_w[0] = 1'b1;       // what left the 64 fraction bits
            x8_h = x8_w[127:64];
            x8_f = x8_w[63:0];
            case (cw[11:10])
            2'd0:    x8_h = x8_h + (((x8_f > 64'h8000000000000000) || ((x8_f == 64'h8000000000000000) && x8_h[0])) ? 64'd1 : 64'd0);
            2'd1:    x8_h = x8_h + ((ram_q[79] && (x8_f != 64'd0)) ? 64'd1 : 64'd0);
            2'd2:    x8_h = x8_h + ((!ram_q[79] && (x8_f != 64'd0)) ? 64'd1 : 64'd0);
            default: ;
            endcase
            x8_r = ram_q[79] ? -$signed(x8_h) : $signed(x8_h);
            if ((x8_r != {{32{sq[31]}}, sq}) || (st_i[32] != (x8_f != 64'd0)) || (st_i[33] != (x8_h != x8_w[127:64])) ||
                ((d_mfmt == MF_I16) && (sq[31:16] != {16{sq[15]}}))) begin
                x8_bad = x8_bad + 1;
                if (x8_bad <= 5) $display("P2I X8-CHECK t=%0t: FIST of %h RC %0d gives %h C1 %b PE %b, expected %h", $time, ram_q, cw[11:10],
                                          sq, st_i[33], st_i[32], x8_r);
            end
        end else
            x8_fistn = x8_fistn + 1;
    end
    if ((state == S_RD0W) && rmv_ld) begin
        x8_ld = x8_ld + 1;
        if (empty[p_sti] || !empty[p_m1]) begin
            x8_bad = x8_bad + 1;
            if (x8_bad <= 5) $display("P2I X8-CHECK t=%0t: FLD ST(i) moved with a stack fault", $time);
        end
    end
    if ((state == S_RD0W) && rmv_st) begin
        x8_st = x8_st + 1;
        if (empty[top]) begin
            x8_bad = x8_bad + 1;
            if (x8_bad <= 5) $display("P2I X8-CHECK t=%0t: FST ST(i) moved with a stack fault", $time);
        end
    end
    if ((d_cls == CLS_CMP) && !i_ftst && ((state == S_FCVT) || ((state == S_RD0W) && !i_mem))) begin
        if (fcx_go) begin
            x8_cmp = x8_cmp + 1;
            x8_a = ram_q[79] ? -$signed({ 2'b00, ram_q[78:0] }) : $signed({ 2'b00, ram_q[78:0] });
            x8_b = fcx_b[79] ? -$signed({ 2'b00, fcx_b[78:0] }) : $signed({ 2'b00, fcx_b[78:0] });
            if (fcx_cc != { x8_a == x8_b, 2'b00, x8_a < x8_b }) begin
                x8_bad = x8_bad + 1;
                if (x8_bad <= 5) $display("P2I X8-CHECK t=%0t: compare %h with %h gives %b", $time, ram_q, fcx_b, fcx_cc);
            end
        end else
            x8_cmpn = x8_cmpn + 1;
    end
end
final $display("[z486] x8 coverage: FILD %0d, FIST %0d (%0d left to fpu_arith), FLD ST(i) %0d, FST ST(i) %0d, compares %0d (%0d left), wrong %0d",
               x8_fild, x8_fist, x8_fistn, x8_ld, x8_st, x8_cmp, x8_cmpn, x8_bad);
// synthesis translate_on
`endif

endmodule
