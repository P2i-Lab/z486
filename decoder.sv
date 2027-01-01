//
// Instruction Decoder
// D1 structural decode and entry point lookup, D2 literal capture and issue set-up
//

`include "z486_platform.svh"
module decoder
    import z486_pkg::*;
(
    input               clk,
    input               reset_n,

    // Prefetch queue interface (two-cursor protocol)
    input        [63:0] k1q,            // registered raw window at the D1 cursor
    input        [63:0] k1q_early,      // speculative next window for entry-ROM preread
    input        [15:0] k1q_early_fl,   // P2i Lab: its flush view (group ROM port B)
    // P2i Lab (timing study 8, grpsrc): the no-flush view's opcode byte by source (prefetch.sv)
    input        [7:0]  k1q_pre_b0_q,   //   from the registered queue (group ROM port A)
    input        [7:0]  k1q_pre_b0_r,   //   from this cycle's fill line (port A2, the ROM copy)
    input        [7:0]  k1q_rom_q,      // P2i Lab (rombyt): the same two, and k1q_early_fl's byte 0, for the first-level ROMs alone
    input        [7:0]  k1q_rom_r,
    input        [7:0]  k1q_rom_fl,
    input               k1q_pre_b0_f,   //   the queue has room for that line (not: the line comes)
    input        [3:0]  k1q_pre_lo_n,   // P2i Lab (romln): the ModR/M address bits behind the queue's byte (port A)
    input        [3:0]  k1q_pre_lo_r,   //   and behind the line's (port A2);
    input               k1q_pre_tgt,    //   the line on its way is a branch target's: b0_r and lo_r stand at that target,
    input               k1q_pre_fl,     //   and a flush in this clock takes them (port A2, not B)
    input        [5:0]  k1q_avail,      // bytes fetched beyond the D1 cursor
    output       [3:0]  k1p_adv,        // D1 cursor advance (0-11 bytes: a prefix,
                                        //   or the whole rest of the instruction
                                        //   at handoff - struct AND literal bytes)
    output       [3:0]  k1p_preread_adv,// structural advance without D2 backpressure
    output              k1p_hold_req,   // P2i Lab: D1 hands off structurally into an occupied
                                        //   D2 (no i_issue in it): the two advances are
                                        //   equal exactly when !k1p_hold_req || i_issue
    // P2i Lab (timing study 8, presel): k1p_preread_adv's three cases, for the prefetch's
    // preread position: 1 (k1p_pre_one), else handoff_adv (k1p_pre_hand), else 0
    output              k1p_pre_one,
    output              k1p_pre_hand,
    output              k1p_one_raw,    // P2i Lab (d1stay): k1p_pre_one, should the byte be in view: no count of the bytes in it
    input               k1q_none,       //   k1q_avail is 0,
    input               k1q_few,        //   0 or 1 (prefetch.sv: from its pointers)
    input        [18:0] k1q_len,        // P2i Lab (len2g): k1q's bits 18:0, from registers of their own
    output       [12:0] k1p_lp,         //   the parts of k1p_pre_ha and k1p_pre_hb, see there
    input               k1q_pfh,        // P2i Lab (pfxh, prefetch.sv): D1's step takes the next instruction's first byte too: 0F,
    input               k1q_pfh66,      //   or 66;
    input               k1q_blk,        //   D1 stands still in this clock (k1q_avail is 0), its window is read again,
    input               k1q_pfu,        //   because that byte was another one: it is given back
    output              k1p_pfc8,       //   eight prefix bytes or more: no 0F is taken behind the next one
    output       [3:0]  k1p_pre_hadv,
    output       [2:0]  k1p_pre_ha,     // P2i Lab (advsum): k1p_pre_hadv's two terms: the opcode side's length,
    output       [2:0]  k1p_pre_hb,     //   the ModR/M side's (SIB byte and displacement)
    input        [31:0] k2q,            // 4 bytes at pop_cursor + k2p_off
    input        [5:0]  k2q_avail,      // bytes fetched beyond that point
    output       [4:0]  k2p_off,        // literal offset from the pop cursor
    output       [4:0]  k2p_lit,        // P2i Lab (k2sel): that in its parts
    output       [2:0]  k2p_sz,
    output              k2p_two,
    output       [31:0] moffs_lit,      // P2i Lab (mofflit): a moffs instruction's address, not extended (its only literal)
    output              pop_now,        // instruction completed D2: pop its bytes
    output       [4:0]  pop_len,        //   (registered length from the skeleton)

    // Mode signals
    input               D,              // Default operand/address size (CS.D bit)
    input               pe_enable,      // Protected mode enable (CR0.PE)
    input               bg_off,         // P2i Lab (thr1): no guessed jump (fast_off, or not at full speed)
    input               fast_off,       // P2i Lab: the 386's own PUSHA/POPA routines

    // Control signals
    input               q_flush,        // Flush decoder on branch
    input               i_issue,        // D2 transfers into EX
    input               i_stop,         // P2i Lab (handlast): i_issue in its terms: what stops it,
    input               i_br,           //   a branch jumps, and it issues beside that,
    input               i_tk,
    input               i_n,            //   none jumps, and it issues without the L1's answer,
    input               i_h,            //   or with it,
    input               i_hit,          //   that answer

    // Decoded instruction output
    output dec_entry_t  i_bus,          // Decoded instruction
    output iss_class_t  d2_cls,         // P2i Lab (d2pre): what its issue asks of it, registered with it
    output       [31:0] d2_disp,        // P2i Lab (eadisp): the displacement of its ModR/M address, a register
    output       [31:0] d2_brd,         // P2i Lab (brdisp): that of a relative branch, extended; bits 31:16 are 0 with a 16-bit operand size
    output              decq_empty,     // Legacy name: unified D2 has no skeleton
    output              decq_has_jmp_call, // JMP/CALL rel in flight (halt speculative prefetch)
    // Microsequencer ROM port B: the skeleton's first word is read ahead
    output              pb_load,        // the skeleton takes a new instruction this edge
    output              pb_load_ns,     // P2i Lab (pbok): the same in a clock in which D2 issues (D1 is ready)
    output       [11:0] pb_entry,       //   and this is its entry point
    output       [11:0] pb_entry_h,     //   P2i Lab (romhalf): the same, for the other half of the microcode ROM's blocks

    // Unified D2 payload and empty-pipe D1 launch
    output dec_entry_t  d2_entry,       // instruction completing D2
    output              d2_push,        // d2_entry is complete this cycle
    output              d1_issue_direct,// handoff has no older D2 skeleton
    output dec_entry_t  d1_issue_entry, // live structural entry for empty-pipe launch
    output logic [7:0]  d1_modrm_raw,   // P2i Lab (tim23, timing only): the byte behind D1's opcode as its register holds it, a ModR/M byte or not
    output logic [7:0]  d1_op_raw,      // P2i Lab (tim24, timing only): D1's opcode as its register holds it, 0F for the pair 0F 8x (a near Jcc)
    output logic        d1_0f_raw,      //   a prefix 0F stands in front of it (0 for that pair)
    output ea_dec_t     d1_ea_raw,      // P2i Lab (earraw): the address registers named by D1's ModR/M and SIB bytes, if they are there
    output              d1_ea_on,       //   the opcode has a ModR/M byte
    output              d1_ea_cx,       //   it is LOOP or JCXZ in one word (loop1): the count register instead
    output              d1_ea_si,       //   it is LODS (lods3): (E)SI
`ifdef P2I_CORE_FAST
    input        [7:0]  bjh_ridx,       // P2i Lab (bjh): the D1 cursor's linear bits 9:2 (prefetch.sv; bjh2)
    input               bjh_we,         //   a counter write (z486.sv, one clock after a Jcc's uStep)
    input        [7:0]  bjh_widx,
    input        [2:0]  bjh_wctr,
    output       [10:0] skel_bjh,       //   the D2 Jcc's {index, counter} as read in D1
    output              skel_bjh_nt,    //   the D2 instruction is a Jcc predicted not taken
    // P2i Lab (dtc): the instructions kept decoded at branch targets, see "DECODED TARGETS" below
    input        [8:0]  dtc_ra,         //   a read's address: linear bits 11:3 of the target of the branch in D2 (dtc2: bit 3 too)
    input               dtc_rd,         //   that read (prefetch.sv tl_rd)
    input               dtc_rel,        //   the branch is a relative one, not a RET
    input        [11:0] dtc_t,          //   the target of the last read (a register)
    input               dtc_hit,        //   its line is kept, and the branch that executes owns the answer
    input               dtc_clr,        //   from now on another line is kept
    input        [7:0]  dtc_clr_i,      //     at this index
    input               dtc_ok,         //   the fast paths are on in the clocks that follow
    input               pe_next,        //   pe_enable in the next clock
    output              dtc_sel,        //   the answer is the decoded instruction at the target
    output              dtc_sel_f,      // P2i Lab (dtcmode): the same for the fetch unit (used in a flush with dtc_hit only)
    output       [2:0]  dtc_sel_p,      // P2i Lab (dtpar): its three parts: it is 1 when all of them are
    output       [4:0]  dtc_end,        //   bits 3:0 of the target + its length
    output              dtx_x,          // P2i Lab (dtx): the entry read is of an instruction that goes on in the next line
    output              dtx_kw,         //   an entry ended in the clock of the read, or this one since
    input               dtx_two,        //   this flush seeds both lines
    output              d1_bg,               // P2i Lab (brt1): D1 holds a branch that is guessed taken...
    output       [13:0] d1_bgd,              //   its displacement, the low bits
    output              d1_bgf,              //   which goes further than a page
    output       [2:0]  d1_bgl,              //   its length
    output              d2_bg,               //   D2's instruction was such a branch in D1 (brtw)
    output dec_entry_t  dtc_entry,      //   that instruction
    output              dtc_take,       //   a flush puts it into D2 now
    input        [7:0]  skl_en,         // P2i Lab (skelen): D2's registers load, one line for each group of them (z486.sv);
    input        [7:0]  skl_q,          //   from the kept target (the flush), not from D1
    input               skelen_break,   //   simulation only: a broken version for the check
    output       [1:0]  skl_lt,         // P2i Lab (litlast): the displacement's and the literal's window comes late, while D2 keeps its instruction;
    input        [1:0]  skl_el,         //   and their own lines (skl_en[5], skl_en[4]) with that
`endif
    output              fetch_blocked   // decoder is waiting for unfetched bytes
);

typedef enum logic [1:0] {
    LIT_NONE = 2'd0,
    LIT_IMM  = 2'd1,
    LIT_DISP = 2'd2
} lit_kind_t;

// The skeleton: a structurally-complete entry plus the literal plan.
// Literal fields (immediate/displacement) and the entry point are pending.
typedef struct packed {
    dec_entry_t entry;
    lit_kind_t  lit1_kind;
    lit_kind_t  lit2_kind;
    logic [2:0] lit1_size;
    logic [2:0] lit2_size;
    logic       lit1_sign_extend;
    logic       lit2_sign_extend;
    logic       lit1_mirror_disp;
    logic       lit2_mirror_disp;
    logic       fields_fit;          // both literal fields fit the first D2 window
    logic       need_sib;
    logic [4:0] body_len;            // bytes from the opcode on (no prefixes, no 0F)
    logic [4:0] adv_len;             // body_len including a SIB byte in view (D1 cursor)
    logic [2:0] pending_imm_size;
    logic       pending_imm_sign_extend;
} decoder_work_t;

`include "pla_control.svh"
`include "pla_entry.svh"
`include "pla_group_row.svh"                       // P2i Lab (grprow)
`include "length_table.svh"

//=============================================================================
// D1 - structural decode
//=============================================================================

// Prefix state is not part of dec_entry_t until a non-prefix opcode is decoded.
// P2i Lab (pfxh): the prefix state came from the byte taken with the instruction in front; its broken versions: prefetch.sv
logic        pfh_d0_r, pfh_d6_r;
logic [2:0]  pfxh_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pfxh_break=%d", pfxh_break_sim)) pfxh_break_sim = 3'd0;
// synthesis translate_on
logic        prefix_66;
logic        prefix_67;
logic        prefix_0f;
logic        prefix_rep;
logic [3:0]  prefix_count;
// P2i Lab (len15, both cores, 2026-12-22): an instruction of more than 15 bytes raises #GP(0), and nothing of it is executed (Intel486
// manual, interrupt 13; issue 21 of nand2mario/z486). It takes the fault where an instruction beyond CS's limit takes its own (z486.sv,
// i_code_limit_r), from the length that D2 holds: bit 4 of it, 16 bytes and more. The length is right up to there: behind 15 prefix bytes
// the next byte goes through the decode tables as an opcode, a prefix or 0F too, and ends the instruction (their rows for the prefix bytes
// count three bytes and more). The count of four bits wrapped before. Nor does it wait for its other bytes: the queue takes a line when
// four words or fewer are left behind the pop cursor, so 17 bytes come for certain, no more, and a longer instruction waited for ever.
// D2 lets it go without its literals. In D1, the clock that takes the 15th byte (prefix bytes, 0F) makes it an instruction that asks for
// two bytes more at most: after 15 prefix bytes the 0F flag is set, so the next byte is no prefix byte and no 0F any more, and the
// addresses are of 16 bits, without a SIB byte. What it does is of no matter, it raises its fault at its first word. (So the way from
// the D1 window to its cursor and to the tables has nothing more to look at than before; a register of its own beside the 0F flag cost
// 0.8 ns there.) The tables of the clock right behind were read without that 0F flag (p2i_pfx16, simulation).
// Check "P2I LEN15"; +p2i_len15_off (simulation only): as before; +p2i_len15_break=N (simulation only, broken versions for the
// programs): 1, 16 bytes still run (z486.sv); 2, no end to the prefix bytes; 3, the bytes that do not come are waited for.
logic       len15_off_sim = 1'b0;
logic [1:0] len15_break_sim = 2'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_len15_off")) len15_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_len15_break=%d", len15_break_sim)) len15_break_sim = 2'd0;
// synthesis translate_on
logic [1:0]  prefix_rep_lock;
logic        prefix_lock;        // P2i Lab: F0 seen, whatever REP / REPNE came after it
logic        lockbr_off_sim = 1'b0;   // P2i Lab (lockbr): see build_struct_work
logic        escud_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_lockbr_off")) lockbr_off_sim = 1'b1;
// P2i Lab (escud): +p2i_escud_off (simulation) lets the undefined ESC opcodes run as before (z486_pkg.sv esc_undefined).
initial if ($test$plusargs("p2i_escud_off")) escud_off_sim = 1'b1;
// synthesis translate_on
logic [2:0]  prefix_seg;
reg         code32_r;     // Local CS.D copy; frontend flush hides its one-cycle update latency.
reg         skel_v;       // D2 holds an instruction


// Byte aliases at the D1 cursor.  The cursor does not advance until the
// skeleton handoff, so during the SIB sub-cycle the sib byte is byte 2.
wire [7:0] opcode = k1q[7:0];
wire [7:0] modrm  = k1q[15:8];
assign d1_modrm_raw = k1q[15:8];                                                         // (tim23)
assign d1_op_raw = k1q[7:0];                                                             // (tim24)
assign d1_0f_raw = prefix_0f;
wire [7:0] sib_b  = k1q[23:16];
wire       data32 = code32_r ^ prefix_66;
wire       addr32 = code32_r ^ prefix_67;
// P2i Lab (crmod, 2026-12-23): MOV to and from CRn, DRn and TRn (0F 20-26) names registers whatever its mod field says: no SIB byte and no
// displacement follow. They were counted, and the next instruction was taken 1 to 5 bytes too far. The Intel 386 and 486 do not look at mod
// (tests on both, told in QEMU's translate.c; the 80386's layout table gives these opcodes a code of their own, B44 in pla_control.svh), nor
// does a later processor. Bit 3 of the length table, "a SIB byte or a displacement can follow", is 0 for them now, and the structure decode
// asks it. Their address, of no use, is formed as before. +p2i_crmod_off (simulation only): as before.
logic      crmod_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_crmod_off")) crmod_off_sim = 1'b1;
// synthesis translate_on
wire [3:0] crmod_was = {crmod_off_sim && prefix_0f && (opcode[7:3] == 5'b00100) && !(opcode[2] && opcode[0]), 3'b000};
// A decode-ROM slot: {recipe ID, 80386 PLA bits 15:12, effective entry}
// (scripts/gen_recipe_rom.py).
localparam int ENTRY_SLOT_BITS = 16 + RECIPE_ID_BITS;
logic [ENTRY_SLOT_BITS-1:0] entry_rom_sel;
// P2i Lab: +p2i_pusha_off (simulation) enters the 386's PUSHA/POPA routines.
logic      pusha_off_sim = 1'b0;
logic      popsr_off_sim = 1'b0;      // +p2i_popsr_off: POP ES / POP DS enter at 0A7 in every mode
logic      lxs_off_sim = 1'b0;        // +p2i_lxs_off: LDS / LES enter at 0BB / 0C2 in every mode
// synthesis translate_off
initial if ($test$plusargs("p2i_pusha_off")) pusha_off_sim = 1'b1;
initial if ($test$plusargs("p2i_popsr_off")) popsr_off_sim = 1'b1;
initial if ($test$plusargs("p2i_lxs_off")) lxs_off_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
// P2i Lab (sh1c, the Fast core, 2026-12-05): +p2i_sh1c_off (simulation) keeps the register shifts
// by an immediate or by 1 on their two words (instr_sh1w below).
logic      sh1c_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sh1c_off")) sh1c_off_sim = 1'b1;
// synthesis translate_on
`endif
`ifdef P2I_CORE_FAST
// P2i Lab (loop1, the Fast core): +p2i_loop1_off (simulation) keeps LOOP and JCXZ on the 80386's routines
// (instr_loop1 below).
logic       loop1_off_sim = 1'b0;
logic flg1_off_sim = 1'b0;                 // P2i Lab (flg1): +p2i_flg1_off, CLC, STC and CMC by their routine
// synthesis translate_off
initial if ($test$plusargs("p2i_flg1_off")) flg1_off_sim = 1'b1;
// synthesis translate_on
// synthesis translate_off
initial if ($test$plusargs("p2i_loop1_off")) loop1_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (shl1, the Fast core, 2026-12-29): +p2i_shl1_off (simulation) keeps SHL r,1 on its shift word and RCL r,1 on its routine
// (instr_shl1 below).
logic       shl1_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_shl1_off")) shl1_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (fmul, the Fast core, 2026-12-05): +p2i_fmul_off (simulation) enters the 386's IMUL /
// MUL routines (instr_fmul below).
logic      fmul_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fmul_off")) fmul_off_sim = 1'b1;
// synthesis translate_on
`endif
`ifdef P2I_CORE_FAST
// P2i Lab (x87rf1, the Fast core): +p2i_x87rf1_off (simulation) keeps the x87 register forms on
// their two-word overlay 9D1 (instr_x87rf1 below).
logic      x87rf1_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_x87rf1_off")) x87rf1_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (m64x, the Fast core): +p2i_m64x_off (simulation) keeps the x87 m64 loads on their
// overlay 9F6 (instr_x87m64x below).
logic      m64x_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_m64x_off")) m64x_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (st4, the Fast core): +p2i_st4_off (simulation) keeps the x87 m32 stores on their six-word overlay
// 9D3 (instr_x87st4 below).
logic      st4_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_st4_off")) st4_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (st8, the Fast core): +p2i_st8_off (simulation) keeps the x87 m64 stores on their overlay A00 (instr_x87st8 below).
logic      st8_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_st8_off")) st8_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (x80, the Fast core): +p2i_x80_off (simulation) keeps FLD m80 and FSTP m80 on their overlays A48 and A30 (als_ld10, als_st10 below).
logic      x80_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_x80_off")) x80_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (sw3, the Fast core): +p2i_sw3_off (simulation) keeps FNSTSW AX on its five-word overlay A10
// (instr_x87sw3 below).
logic      sw3_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sw3_off")) sw3_off_sim = 1'b1;
// synthesis translate_on
// P2i Lab (wait1, the Fast core): +p2i_wait1_off (simulation) keeps WAIT on the 80386 routine 3BD
// (instr_wait1 below).
logic      wait1_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_wait1_off")) wait1_off_sim = 1'b1;
// synthesis translate_on
`endif
logic [ENTRY_SLOT_BITS-1:0] group_rom_sel;

wire consume_prefix = !prefix_0f && is_prefix(opcode) &&
                      (k1q_avail >= 6'd1);
`ifdef P2I_CORE_FAST
// P2i Lab (njcc, the Fast core, 2026-12-16): a near Jcc (0F 80-8F) takes one D1 clock, not two: its two
// opcode bytes are decoded as one opcode. The decode tables' row of a 0F byte without prefix_0f
// (pla_control.svh, length_table.svh, pla_entry_rom.hex: a row nothing read) is the near Jccs', one
// entry for the sixteen; the condition and the kept opcode come from the second byte, in view or not:
// D1 hands the pair off only with both bytes (s_len 2), and a wrong guess from a byte not fetched yet
// only waits for it, or takes the 0F on its own clock as before. The other 0F opcodes keep their two
// clocks. The fast-off switch and +p2i_njcc_off (simulation) keep them for the Jccs too;
// +p2i_njcc_break=N (broken on purpose): 1 the condition's bit 0 from the 0F byte, 2 the literal's
// sign (bjcc) from its first byte.
logic njcc_off_sim = 1'b0;
logic njcc_brk1_sim = 1'b0;
logic njcc_brk2_sim = 1'b0;
// synthesis translate_off
int   njcc_brk_sim = 0;
initial if ($test$plusargs("p2i_njcc_off")) njcc_off_sim = 1'b1;
initial if ($value$plusargs("p2i_njcc_break=%d", njcc_brk_sim)) begin
    njcc_brk1_sim = (njcc_brk_sim == 1);
    njcc_brk2_sim = (njcc_brk_sim == 2);
end
// synthesis translate_on
wire njcc_row  = !prefix_0f && (k1q_len[7:0] == 8'h0f); // the pair's table row (len2g: from the length's own registers)
wire njcc_pair = (modrm[7:4] == 4'h8) && !fast_off && !njcc_off_sim;
`else
wire njcc_row  = 1'b0;
wire njcc_pair = 1'b0;
`endif
wire consume_0f     = !prefix_0f && (opcode == 8'h0f) &&
                      (k1q_avail >= 6'd1) && !njcc_pair;

`Z486_KEEP_NODE wire d1_hm;              // P2i Lab (hasmod, below): D1's opcode has a ModR/M byte
decoder_work_t struct_work;
logic [2:0]    struct_len;
// Some simulators do not include signals referenced only inside a task in an
// always_comb sensitivity set. Pass the task's live decode inputs explicitly
// so structural decode is reevaluated when the D1 window advances.
wire [53+16+17+2*RECIPE_ID_BITS:0] struct_work_inputs = {
    k1p_lp, k1p_pre_ha, d1_hm,                                                    // P2i Lab (len2g, hasmod)
    opcode, modrm, sib_b, prefix_0f, prefix_rep, prefix_count, data32, addr32,    // (njcc_row: from them)
    prefix_rep_lock, prefix_seg, entry_rom_sel, group_rom_sel, pe_enable
};
// P2i Lab (entals, timing only, 2026-12-17): the routines that take the place of the tables' one. The x87's six (below) were found by
// comparing the tables' answer with six addresses, and a chain of selects stood behind that, in front of the microcode memory's
// address. The opcode, its second byte and the operand size say the same: scripts/ucode_optimize.py's overlays give
//   9D1 (x87rf1): D8, D9, DA, DC, DD, DE with a register, DF /0../3 with a register      -> B30, one word
//   9F6 (m64x):   DC with memory, DD /0 and DF /5 with memory                            -> B38, both double words at once
//   9D3 (st4):    D9 and DB, /2 and /3 with memory, 32-bit operand size                  -> B34 (with 16-bit 9D3's first word makes
//                 the store four bytes wide)
//   A10 (sw3):    DF /4 with a register, FNSTSW AX                                       -> B3C
//   A00 (st8):    DD /2 and /3, DF /7 with memory, 32-bit operand size                   -> B40
//   3BD (wait1):  9B, WAIT                                                               -> B32 (it retires there when the x87 is quiet,
//                 or falls back to 3BD)
// The recipe stays the tables' one. The fast-off switch and +p2i_x87rf1_off, +p2i_m64x_off, +p2i_st4_off, +p2i_sw3_off, +p2i_st8_off,
// +p2i_wait1_off (simulation) keep the routines; so does the 486 core. Check "P2I ENTALS" (simulation): the six against the tables' answer,
// for every instruction handed on. +p2i_entals_break=1, 2 (simulation only, broken versions for it): FNSTSW AX is taken for a register
// form; the operand size of an m32 store is not looked at.
decoder_work_t struct_work_raw;
logic          als_oth_go;
logic [11:0]   als_oth_ep;
always_comb build_struct_work(struct_work_inputs, struct_work_raw, struct_len, als_oth_go, als_oth_ep);
`ifdef P2I_CORE_FAST
logic [1:0] entals_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_entals_break=%d", entals_break_sim)) entals_break_sim = 2'd0;
// synthesis translate_on
wire als_esc  = !prefix_0f && (opcode[7:3] == 5'b11011) && !fast_off;
wire als_rgf  = (modrm[7:6] == 2'b11);
wire als_rf1  = als_esc && als_rgf && (opcode[2:0] != 3'd3) &&
                !((opcode[2:0] == 3'd7) && modrm[5] && (entals_break_sim != 2'd1)) && !x87rf1_off_sim;
wire als_m64x = als_esc && !als_rgf && ((opcode[2:0] == 3'd4) || ((opcode[2:0] == 3'd5) && (modrm[5:3] == 3'd0)) ||
                                        ((opcode[2:0] == 3'd7) && (modrm[5:3] == 3'd5))) && !m64x_off_sim;
wire als_st4  = als_esc && !als_rgf && ((opcode[2:0] == 3'd1) || (opcode[2:0] == 3'd3)) && (modrm[5:4] == 2'b01) &&
                (data32 || (entals_break_sim == 2'd2)) && !st4_off_sim;
wire als_sw3  = als_esc && als_rgf && (opcode[2:0] == 3'd7) && (modrm[5:3] == 3'd4) && !sw3_off_sim;
wire als_st8  = als_esc && !als_rgf && (((opcode[2:0] == 3'd5) && (modrm[5:4] == 2'b01)) ||
                                        ((opcode[2:0] == 3'd7) && (modrm[5:3] == 3'd7))) && data32 && !st8_off_sim;
wire als_w1   = !prefix_0f && (opcode == 8'h9B) && !fast_off && !wait1_off_sim;
wire als_ld10 = als_esc && !als_rgf && (opcode[2:0] == 3'd3) && (modrm[5:3] == 3'd5) && !x80_off_sim;                    // (x80) DB /5, FLD m80
wire als_st10 = als_esc && !als_rgf && (opcode[2:0] == 3'd3) && (modrm[5:3] == 3'd7) && data32 && !x80_off_sim;          // (x80) DB /7, FSTP m80
wire als_x87  = als_rf1 || als_m64x || als_st4 || als_sw3 || als_st8 || als_w1 || als_ld10 || als_st10;
// synthesis translate_off
wire [11:0] als_x87_ep = ({12{als_rf1}} & UADDR_X87_RF1) | ({12{als_m64x}} & UADDR_X87_M64X) | ({12{als_st4}} & UADDR_X87_ST4) |                // (entflat: for the check)
                         ({12{als_sw3 && !als_rf1}} & UADDR_X87_SW3) | ({12{als_st8}} & UADDR_X87_ST8) | ({12{als_w1}} & UADDR_WAIT1) |
                         ({12{als_ld10}} & UADDR_X87_LD10) | ({12{als_st10}} & UADDR_X87_ST10);                                       // (x80)
// synthesis translate_on
`else
wire        als_x87 = 1'b0;
wire [11:0] als_x87_ep = 12'h000;
`endif
// P2i Lab (entflat, timing only, both cores, 2026-12-23): the way from D1's window to the microcode memory's port B, on the other side of the
// chip, went through nine to eleven gates: whether the opcode has a routine of its own (build_struct_work's oth_go: its tests stand in a
// chain, LOCK's with the opcode's table in front), then which one, one behind the other. Now each group of tests looks at the window by itself
// and they meet in one gate (als_go). Which routine it is needs only what tells the candidates apart, given that one of them it is (ef_w).
// #UD for LOCK, then for an ESC opcode that is no instruction, go first as before. Check "P2I ENTFLAT" (simulation), in every clock against
// build_struct_work's answer. +p2i_entflat_break=N (simulation only, broken versions for it): 1, the ESC opcodes that are no instructions run;
// 2, LDS and LES in real mode take each other's routine; 3, LOCK is taken with a register.
logic [1:0] entflat_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_entflat_break=%d", entflat_break_sim)) entflat_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (p5): +p2i_p5_off (simulation only): the Fast core without the Pentium's instructions, as before
logic p5_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_p5_off")) p5_off_sim = 1'b1;
// synthesis translate_on
wire ef_r     = (modrm[7:6] == 2'b11);
wire ef_nrl   = (prefix_rep_lock == PREFIX_NOREPLOCK);
wire ef_lk_ok = (!ef_r || (entflat_break_sim == 2'd3)) && (prefix_0f ?
                    ((opcode == 8'hAB) || (opcode == 8'hB3) || (opcode == 8'hBB) || ((opcode == 8'hBA) && modrm[5] && (modrm[4:3] != 2'b00)) ||
`ifdef P2I_CORE_FAST
                     ((opcode == 8'hC7) && (modrm[5:3] == 3'd1)) ||                                 // (p5: CMPXCHG8B)
`endif
                     (opcode[7:1] == 7'b1011000) || (opcode[7:1] == 7'b1100000)) :
                    (((opcode[7:6] == 2'b00) && (opcode[2:1] == 2'b00) && (opcode[5:3] != 3'b111)) ||
                     ((opcode[7:2] == 6'b100000) && (modrm[5:3] != 3'b111)) || ((opcode[7:1] == 7'b1111011) && (modrm[5:4] == 2'b01)) ||
                     ((opcode[7:1] == 7'b1111111) && (modrm[5:4] == 2'b00)) || (opcode[7:1] == 7'b1000011)));
wire ef_lk    = prefix_lock && !ef_lk_ok;                                                         // LOCK where it may not stand
wire ef_eu    = !prefix_0f && (opcode[7:3] == 5'b11011) && esc_undefined(opcode[2:0], modrm) && !escud_off_sim && (entflat_break_sim != 2'd1);
`Z486_KEEP_NODE wire als_ud = ef_lk || ef_eu;
`ifdef P2I_CORE_FAST
`Z486_KEEP_NODE wire ef_g0 = prefix_0f && ((opcode[7:3] == 5'b11001) || (opcode[7:1] == 7'b1100000) || (opcode[7:1] == 7'b1011000) ||
                                           (opcode[7:1] == 7'b0000100) || ((opcode == 8'hAF) && !fast_off && !fmul_off_sim));
// P2i Lab (p5, 2026-12-28): the Pentium's instructions: CPUID, WRMSR, RDTSC, RDMSR, CMPXCHG8B m64, MOV from and to CR4
`Z486_KEEP_NODE wire ef_g4 = prefix_0f && !p5_off_sim &&
                             ((opcode == 8'hA2) || (opcode == 8'h30) || (opcode == 8'h31) || (opcode == 8'h32) || ((opcode == 8'hC7) && !ef_r && (modrm[5:3] == 3'd1)) ||
                              (((opcode == 8'h20) || (opcode == 8'h22)) && (modrm[5:3] == 3'd4)));
`Z486_KEEP_NODE wire ef_g1 = !prefix_0f && !fast_off &&                                                                  // without a ModR/M byte's help
                             (((opcode[7:1] == 7'b0110000) && !pusha_off_sim) ||
                              (((opcode == 8'h07) || (opcode == 8'h1F) || (opcode == 8'h17)) && !pe_enable && !popsr_off_sim) ||
                              ((opcode[7:1] == 7'b1110001) && (data32 == addr32) && ef_nrl && !prefix_lock && !loop1_off_sim) ||
                              (((opcode == 8'hF5) || (opcode[7:1] == 7'b1111100)) && ef_nrl && !prefix_lock && !flg1_off_sim) ||          // (flg1)
                              ((opcode == 8'h9B) && !wait1_off_sim) || (((opcode == 8'h69) || (opcode == 8'h6B)) && !fmul_off_sim));
`Z486_KEEP_NODE wire ef_g2 = !prefix_0f && !fast_off &&
                             (((opcode[7:1] == 7'b1100010) && !ef_r && !pe_enable && !lxs_off_sim) ||
                              ((opcode[7:5] == 3'b110) && (opcode[3:1] == 3'b000) && ef_r && (modrm[4:3] != 2'b10) && (modrm[5:3] != 3'd3) && ef_nrl && !sh1c_off_sim) ||
                              ((opcode[7:1] == 7'b1101000) && ef_r && ((modrm[5:3] == 3'd4) || (modrm[5:3] == 3'd2)) && ef_nrl && !shl1_off_sim) ||      // (shl1)
                              ((opcode[7:1] == 7'b1111011) && (modrm[5:4] == 2'b10) && !fmul_off_sim));
`Z486_KEEP_NODE wire ef_g3 = als_rf1 || als_m64x || als_st4 || als_sw3 || als_st8 || als_ld10 || als_st10;                // (x80)
wire ef_shl1 = ((modrm[5:3] == 3'd4) || (modrm[5:3] == 3'd2)) && !shl1_off_sim;                                          // (shl1) of D0 D1 with a register
`else
wire ef_g0 = prefix_0f && ((opcode[7:3] == 5'b11001) || (opcode[7:1] == 7'b1100000) || (opcode[7:1] == 7'b1011000) || (opcode[7:1] == 7'b0000100));
wire ef_g1 = !prefix_0f && !fast_off && (((opcode[7:1] == 7'b0110000) && !pusha_off_sim) ||
                                         (((opcode == 8'h07) || (opcode == 8'h1F) || (opcode == 8'h17)) && !pe_enable && !popsr_off_sim));
wire ef_g2 = !prefix_0f && !fast_off && (opcode[7:1] == 7'b1100010) && !ef_r && !pe_enable && !lxs_off_sim;
wire ef_g4 = 1'b0;
wire ef_g3 = 1'b0;
wire ef_shl1 = 1'b0;
`endif
logic [11:0] ef_w;                                                                                // which one, given that it is one
always_comb begin
    if (prefix_0f)
`ifdef P2I_CORE_FAST
        ef_w = !opcode[7]           ? (opcode[5] ? {5'b11000, opcode[4], opcode[1:0], 4'h0}       // 20 22 30 31 32 (p5)
                                                 : UADDR_INVD) :                                  // 08 09
               !opcode[6]           ? (opcode[3] ? (ef_r ? UADDR_FMUL_RR : UADDR_FMUL_RM)         // AF
                                      : opcode[4] ? (ef_r ? UADDR_CMPXCHG_R : UADDR_CMPXCHG_M)    // B0 B1
                                                 : UADDR_P5_CPUID) :                              // A2 (p5)
                                      (opcode[3] ? UADDR_BSWAP                                    // C8-CF
                                      : opcode[2] ? UADDR_P5_CX8                                  // C7 (p5)
                                                 : (ef_r ? UADDR_XADD_R : UADDR_XADD_M));         // C0 C1
`else
        ef_w = !opcode[7]           ? UADDR_INVD :                                                // 08 09
               !opcode[6]           ? (opcode[3] ? (ef_r ? UADDR_FMUL_RR : UADDR_FMUL_RM)         // AF
                                                 : (ef_r ? UADDR_CMPXCHG_R : UADDR_CMPXCHG_M)) :  // B0 B1
                                      (opcode[3] ? UADDR_BSWAP                                    // C8-CF
                                                 : (ef_r ? UADDR_XADD_R : UADDR_XADD_M));         // C0 C1
`endif
    else
        case (opcode[7:6])
            2'b00:   ef_w = (opcode[4:3] == 2'b10) ? UADDR_POPSS_RM : UADDR_POPSR_RM;             // 17; 07 1F
            2'b01:   ef_w = opcode[3] ? (ef_r ? UADDR_FMUL_IMM_R : UADDR_FMUL_IMM_M)              // 69 6B
                                      : (opcode[0] ? UADDR_POPA486 : UADDR_PUSHA486);             // 61 60
            2'b10:   ef_w = UADDR_WAIT1;                                                          // 9B
            default:
                if (opcode[5])
                    ef_w = opcode[4] ? ((opcode[2:1] != 2'b11) ? UADDR_FLG1 :                      // F5 F8 F9 (flg1)
                                        ef_r ? UADDR_FMUL_MD_R : UADDR_FMUL_MD_M)                 // F6 F7
                                     : (opcode[0] ? UADDR_JCXZ1 : UADDR_LOOP1);                   // E3 E2
                else if (opcode[4:3] == 2'b11)                                                    // D8-DF
                    ef_w = ef_r ? (((opcode[2:0] == 3'd7) && modrm[5]) ? UADDR_X87_SW3 : UADDR_X87_RF1) :
                           !opcode[2] ? (!modrm[5] ? UADDR_X87_ST4 : modrm[4] ? UADDR_X87_ST10 : UADDR_X87_LD10) :      // (x80)
                           (opcode[0] && modrm[4]) ? UADDR_X87_ST8 : UADDR_X87_M64X;
                else if (opcode[2])                                                               // C5 C4
                    ef_w = (opcode[0] ^ (entflat_break_sim == 2'd2)) ? UADDR_LDS_RM : UADDR_LES_RM;
                else
                    ef_w = opcode[4] ? (ef_shl1 ? 12'h01D : 12'h106) : 12'h0FA;                   // D0 D1 (shl1: /4 /2); C0 C1
        endcase
end
`Z486_KEEP_NODE wire        als_go = als_ud || ef_g0 || ef_g1 || ef_g2 || ef_g3 || ef_g4;
`Z486_KEEP_NODE wire [11:0] als_ep = als_ud ? (ef_lk ? UADDR_INVALID_LOCK : UADDR_ESC_UD) : ef_w;
// synthesis translate_off
wire        p2i_ef_go = als_oth_go || als_x87;
wire [11:0] p2i_ef_ep = als_oth_go ? als_oth_ep : als_x87_ep;
longint     p2i_ef_n[4];
initial for (int k = 0; k < 4; k++) p2i_ef_n[k] = 0;
always @(posedge clk) if (reset_n && (^{p2i_ef_go, als_go, opcode, modrm} !== 1'bx)) begin
    if ((als_go !== p2i_ef_go) || (p2i_ef_go && (als_ep !== p2i_ef_ep)))
        $fatal(1, "P2I ENTFLAT MISMATCH: opcode %02x %02x (0F %b, LOCK %b, PE %b): a routine of its own %b at %03x, by the chain %b at %03x", opcode, modrm, prefix_0f,
               prefix_lock, pe_enable, als_go, als_ep, p2i_ef_go, p2i_ef_ep);
    if (d1_handoff && !q_flush) begin
        if (als_ud) p2i_ef_n[0] <= p2i_ef_n[0] + 1; else if (ef_g0) p2i_ef_n[1] <= p2i_ef_n[1] + 1;
        else if (ef_g3) p2i_ef_n[3] <= p2i_ef_n[3] + 1; else if (als_go) p2i_ef_n[2] <= p2i_ef_n[2] + 1;
    end
end
final $display("[decoder] entflat coverage: #UD %0d, behind 0F %0d, one byte %0d, x87 %0d", p2i_ef_n[0], p2i_ef_n[1], p2i_ef_n[2], p2i_ef_n[3]);
// synthesis translate_on
always_comb begin
    struct_work = struct_work_raw;
    struct_work.entry.entry_point = als_go ? als_ep : struct_work_raw.entry.entry_point;
end

wire struct_bytes_ok = k1q_avail >= {3'b000, struct_len};

// skel_free: d2_done's terms are k2q_avail / out_full / phase - all
// register-derived, never i_issue (L1) - so the same-edge free is legal.
wire d2_done;
// D1 holds its instruction until D2 takes it (no buffer between them).
// synthesis translate_off
wire d1_slot_ready = !skel_v || i_issue;                                                  // (handlast: for its check)
// synthesis translate_on

// D1 decodes opcode, ModR/M and SIB together, as decoder 31 always takes
// three bytes on K1Q (US5293592). An instruction with a SIB byte waits until
// that byte is in view; the decoded address mode then goes to D2 in the
// skeleton, where the address is formed.
wire sib_in_view = k1q_avail >= 6'd3;
wire d1_struct_ready = struct_bytes_ok &&
                       (!struct_work.need_sib || sib_in_view);
wire d1_preread_handoff = !consume_prefix && !consume_0f && d1_struct_ready;
// P2i Lab (handlast, timing only, both cores, 2026-12-24): D1 HANDS OVER, THE L1'S ANSWER LAST. The issue went into the decoder's own copy of it, across the chip,
// then into the load line of each of D1's registers (prefixes, the branch's history, D2's state): two gates and two far hops behind that answer, or behind what
// stops the issue. With the answer and without it are now made beside D1, its own readiness in both; the answer chooses in the registers' gate.
// Check "P2I HANDLAST" (simulation): the former expression, in every clock. +p2i_handlast_break=N (simulation only, broken versions for it): 1, the answer is
// not asked; 2, what stops the issue does not stop the hand-over.
logic [1:0] handlast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_handlast_break=%d", handlast_break_sim)) handlast_break_sim = 2'd0;
// synthesis translate_on
wire                 hnd_st = i_stop && (handlast_break_sim != 2'd2);
`Z486_KEEP_NODE wire hnd_a  = d1_preread_handoff && (!skel_v || (!hnd_st && (i_br ? i_tk : i_n)));
`Z486_KEEP_NODE wire hnd_b  = d1_preread_handoff && !hnd_st && !i_br && i_h;
wire                 d1_handoff = hnd_a || (hnd_b && (i_hit || (handlast_break_sim == 2'd1)));
// synthesis translate_off
longint p2i_hnd_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (d1_handoff !== (!consume_prefix && !consume_0f && d1_slot_ready && d1_struct_ready))
        $fatal(1, "P2I HANDLAST MISMATCH: D1 hands over %b, before %b (ready %b, D2 full %b, issue %b; stop %b, branch %b %b, without the L1 %b, with it %b %b)", d1_handoff,
               !consume_prefix && !consume_0f && d1_slot_ready && d1_struct_ready, d1_preread_handoff, skel_v, i_issue, i_stop, i_br, i_tk, i_n, i_h, i_hit);
    if (hnd_a && !skel_v) p2i_hnd_n[0] <= p2i_hnd_n[0] + 1; else if (hnd_a) p2i_hnd_n[1] <= p2i_hnd_n[1] + 1; else if (d1_handoff) p2i_hnd_n[2] <= p2i_hnd_n[2] + 1;
end
final $display("[decoder] handlast coverage: hand-overs into an empty D2 %0d, behind an issue %0d, behind one that the L1's answer lets go %0d", p2i_hnd_n[0], p2i_hnd_n[1], p2i_hnd_n[2]);
// synthesis translate_on
// synthesis translate_off
`ifdef P2I_CORE_FAST
wire [11:0] p2i_als_e = struct_work_raw.entry.entry_point;
wire [7:0]  p2i_als_old = { (p2i_als_e == 12'hA48) && !fast_off && !x80_off_sim,                    // (x80)
                            (p2i_als_e == 12'hA30) && data32 && !fast_off && !x80_off_sim,
                            (p2i_als_e == 12'h9D1) && !fast_off && !x87rf1_off_sim,
                            (p2i_als_e == 12'h9F6) && !fast_off && !m64x_off_sim,
                            (p2i_als_e == 12'h9D3) && data32 && !fast_off && !st4_off_sim,
                            (p2i_als_e == 12'hA10) && !fast_off && !sw3_off_sim,
                            (p2i_als_e == 12'hA00) && data32 && !fast_off && !st8_off_sim,
                            (p2i_als_e == UADDR_WAIT) && !prefix_0f && (opcode == 8'h9B) && !fast_off && !wait1_off_sim };
longint     p2i_als_n[8];
initial for (int k = 0; k < 8; k++) p2i_als_n[k] = 0;
wire        p2i_als_skip;                    // (len15: p2i_pfx16)
always @(posedge clk)
    if (reset_n && d1_handoff && !q_flush && !p2i_als_skip && (^p2i_als_e !== 1'bx)) begin
        if ({als_ld10, als_st10, als_rf1, als_m64x, als_st4, als_sw3, als_st8, als_w1} !== p2i_als_old)
            $fatal(1, "P2I ENTALS MISMATCH: %02x %02x 0f=%b data32=%b, routine %03x of the tables: found %b, before %b", opcode, modrm, prefix_0f,
                   data32, p2i_als_e, {als_ld10, als_st10, als_rf1, als_m64x, als_st4, als_sw3, als_st8, als_w1}, p2i_als_old);
        for (int k = 0; k < 8; k++) if (p2i_als_old[k]) p2i_als_n[k] = p2i_als_n[k] + 1;
    end
final $display("[decoder] entals coverage: wait1 %0d st8 %0d sw3 %0d st4 %0d m64x %0d rf1 %0d st10 %0d ld10 %0d", p2i_als_n[0], p2i_als_n[1], p2i_als_n[2],
               p2i_als_n[3], p2i_als_n[4], p2i_als_n[5], p2i_als_n[6], p2i_als_n[7]);
`endif
// synthesis translate_on

// synthesis translate_off
`ifdef X87_FPU64
// P2i Lab (escud): "P2I ESCUD" (simulation): the undefined ESC opcodes (z486_pkg.sv esc_undefined) are those that the FPU's decoder puts in
// no class, but for FNOP, FNENI, FNDISI and FNSETPM; the count shows that some were met.
wire [3:0] p2i_eu_cls;
wire [10:0] p2i_eu_fop = {opcode[2:0], modrm};
longint    p2i_eu_n = 0;
fpu_decode p2i_eu_dec (.fop(p2i_eu_fop), .cls(p2i_eu_cls), .sub(), .mfmt(), .dest_sti(), .rev(), .pops(), .nowait(), .ctrl());
wire       p2i_eu_ref = (p2i_eu_cls == 4'd0) && (p2i_eu_fop != 11'h1D0) && (p2i_eu_fop != 11'h3E0) && (p2i_eu_fop != 11'h3E1) &&
                        (p2i_eu_fop != 11'h3E4);
always @(posedge clk)
    if (reset_n && d1_handoff && !q_flush && !prefix_0f && !prefix_lock && (opcode[7:3] == 5'b11011) && !escud_off_sim) begin
        if ((struct_work.entry.entry_point == UADDR_ESC_UD) !== p2i_eu_ref)
            $fatal(1, "P2I ESCUD MISMATCH: %02x %02x enters at %03x, class %0d of the FPU", opcode, modrm, struct_work.entry.entry_point, p2i_eu_cls);
        if (p2i_eu_ref) p2i_eu_n <= p2i_eu_n + 1;
    end
final $display("[decoder] escud coverage: undefined ESC opcodes %0d", p2i_eu_n);
`endif
// synthesis translate_on

// Preread the macro-entry PLA from M10K one cycle before D1 handoff. The
// speculative cursor deliberately ignores D2 backpressure; when D1 cannot
// advance, retain the entry corresponding to its current window. This removes
// both the combinational PLA and D2/VIPT readiness from the ucode-ROM address.
logic prefix_0f_early, prefix_rep_early;
always_comb begin
    prefix_0f_early = prefix_0f;
    prefix_rep_early = prefix_rep;
    if (q_flush) begin
        prefix_0f_early = 1'b0;
        prefix_rep_early = 1'b0;
    end else begin
        if (consume_0f)
            prefix_0f_early = 1'b1;
        else if (consume_prefix && ((opcode == 8'hf2) || (opcode == 8'hf3)))
            prefix_rep_early = 1'b1;
        if (d1_preread_handoff) begin
            prefix_0f_early = 1'b0;
            prefix_rep_early = 1'b0;
        end
        if ((consume_prefix || d1_preread_handoff) && k1q_pfh && !k1q_pfh66) prefix_0f_early = 1'b1;     // (pfxh)
        if (k1q_pfu && pfh_d0_r) prefix_0f_early = 1'b0;
    end
end

// P2i Lab (entdup, timing only, 2026-12-17): the first-level ROM is read as the second-level one is (grpsrc, below): port A at the address of
// the queue's byte, a copy of the ROM at that of the fill's byte, port B at that of the flush view, without a select in front of the
// address. Both levels pick their word behind the ROM with one registered select of two bits: the queue's, the fill's, the flush's or the
// held one, one gate where there were three for the second level. Check "P2I ENTDUP" (simulation) against the former reads and selects.
// +p2i_entdup_break=N (simulation only, broken versions for it): 1, the fill's word is not taken; 2, nor the flush's.
// P2i Lab (d1stay, timing only, both cores, 2026-12-24; prefetch.sv): the ROMs' addresses do not ask whether D1 goes on: port A, with one byte in view or none,
// stands at D1's own place, with the prefixes there are; else at the next one, with what the byte in view leaves: a 0F, a REP in front of the opcode, or none.
// Port A2 the same, at D1's place only without a byte in view. Whether D1 goes on is asked by the pick of the words, behind them (entry_pick_n).
// +p2i_d1stay_break=N (simulation only, broken versions): 1 to 4, see prefetch.sv; 5, a D1 that waits with one byte in view keeps its words; 6, with none takes
// the queue's; 7, port A2 without a byte in view has no prefixes.
logic [2:0] d1stay_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_d1stay_break=%d", d1stay_break_sim)) d1stay_break_sim = 3'd0;
// synthesis translate_on
wire [7:0] ln_op = k1q_len[7:0];                                                          // the window's byte 0, from the length's registers (len2g)
`ifdef P2I_CORE_FAST
wire       ln_pair = (k1q_len[15:12] == 4'h8) && !fast_off && !njcc_off_sim;              // njcc_pair
`else
wire       ln_pair = 1'b0;
`endif
wire       one_0f  = !prefix_0f && (ln_op == 8'h0f) && !ln_pair;                          // consume_0f, should the byte be in view
`Z486_KEEP_NODE wire one_raw = one_0f || (!prefix_0f && is_prefix(ln_op)) || k1q_blk;                // ...or consume_prefix
// P2i Lab (pfxh): with a hint the next instruction begins behind its 0F; while D1 stands still the ROMs are read for D1's own place, without an 0F that is given back
assign k1p_pfc8 = prefix_count[3];
wire       pfh_0f = k1q_pfh && !k1q_pfh66;
wire       pfh_own0f = prefix_0f && !(k1q_pfu && pfh_d0_r);
assign k1p_one_raw = one_raw;
wire       one_rep = one_raw && (prefix_rep || (ln_op == 8'hf2) || (ln_op == 8'hf3));
`Z486_KEEP_NODE wire prefix_0f_nf  = (k1q_few || k1q_blk) ? pfh_own0f  : (one_0f || pfh_0f);
`Z486_KEEP_NODE wire prefix_rep_nf = (k1q_few || k1q_blk) ? prefix_rep : one_rep;
// P2i Lab (romln, timing only, 2026-12-23; prefetch.sv): the ROMs' copies read the line that comes, and stand at a branch's target while the line on its way is
// one's: without D1's prefixes then. The place in the line has the two cases of D1's advance in gates of its own.
// +p2i_romln_break=4 (simulation only, a broken version for the checks ENTDUP and GRPSRC below): D1's prefixes at a target too.
logic [2:0] romln_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_romln_break=%d", romln_break_sim)) romln_break_sim = 3'd0;
// synthesis translate_on
wire k1q_pre_tgx = k1q_pre_tgt && (romln_break_sim != 3'd4);
`Z486_KEEP_NODE wire prefix_0f_ln  = !k1q_pre_tgx && ((k1q_none || k1q_blk) ? pfh_own0f && (d1stay_break_sim != 3'd7) : one_0f);         // (d1stay; pfxh: D1's own ones while it stands still)
`Z486_KEEP_NODE wire prefix_rep_ln = !k1q_pre_tgx && ((k1q_none || k1q_blk) ? prefix_rep && (d1stay_break_sim != 3'd7) : one_rep);
`Z486_BLOCK_RAM reg [4*ENTRY_SLOT_BITS-1:0] entry_rom [0:1023];
initial $readmemh("pla_entry_rom.hex", entry_rom);
`Z486_BLOCK_RAM reg [4*ENTRY_SLOT_BITS-1:0] entry_rom2 [0:1023];
initial $readmemh("pla_entry_rom.hex", entry_rom2);
reg [4*ENTRY_SLOT_BITS-1:0] entry_rom_qa;
reg [4*ENTRY_SLOT_BITS-1:0] entry_rom_qa2;
reg [4*ENTRY_SLOT_BITS-1:0] entry_rom_qb;
always_ff @(posedge clk) begin
    entry_rom_qa  <= entry_rom[{k1q_rom_q, prefix_rep_nf, prefix_0f_nf}];              // (rombyt)
    entry_rom_qa2 <= entry_rom2[{k1q_rom_r, prefix_rep_ln, prefix_0f_ln}];
    entry_rom_qb  <= entry_rom[{k1q_rom_fl, 2'b00}];
end
logic [1:0] entdup_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_entdup_break=%d", entdup_break_sim)) entdup_break_sim = 2'd0;
// (the former single read; d1stay: at the former place, k1q_early, with the former prefixes)
wire [9:0] entry_rom_addr = {k1q_early[7:0],
                             prefix_rep_early, prefix_0f_early};
reg [4*ENTRY_SLOT_BITS-1:0] entry_rom_q;
always_ff @(posedge clk)
    entry_rom_q <= entry_rom[entry_rom_addr];
// synthesis translate_on

// The second-level group entries are preread the same way, from the
// predicted opcode's group row (as in 16-bit protected mode, which keeps every
// group distinct) and the predicted ModR/M.reg and memory bit. A held window
// was predicted to hand off, so its ModR/M byte was already in view.
// P2i Lab: q_flush no longer selects the address. Port A reads the no-flush view (the
// preread window and the no-flush branch of prefix_0f_early above), port B the flush view
// (the target window, 0F clear), and the registered q_flush picks the port's word next cycle:
// the word the old single read latched at the q_flush-selected address, on the same cycle.
// P2i Lab (timing study 8, grpsrc): the no-flush view's opcode byte is this cycle's fill byte
// when the fill writes its slot, else the registered queue byte (prefetch.sv, k1q_pre_b0_*).
// Port A reads the queue byte's row, a copy of the ROM (group_entry_rom2) the fill byte's row,
// both with the same ModR/M bits, and the registered fill flag picks the word next cycle:
// ROM[{row(f ? r : q), lo}] = f ? ROM[{row(r), lo}] : ROM[{row(q), lo}], the old word. The fill
// line reaches the address through a 16:1 select and the PLA only, and good_ack ends at the
// fill flag's flop.
// P2i Lab (grprow, timing only, 2026-12-17): the ROM holds the same words in other rows (pla_group_row.hex, scripts/gen_group_row.py):
// every bit of the row's number is one gate behind the opcode byte, where the group's number was three (pla_group_lookup). The check
// "group ROM preread mismatch" below compares each word used with the former image at the former address. +p2i_grprow_break (simulation
// only, a broken version for it): one bit of every row's number inverted.
logic grprow_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_grprow_break")) grprow_break_sim = 1'b1;
// synthesis translate_on
wire [9:0] grprow_x = {5'd0, grprow_break_sim, 4'd0};
// P2i Lab (romln): port A the queue's byte, port A2 the line's, each with the byte behind it (prefetch.sv)
`Z486_KEEP_NODE wire [9:0] group_rom_addr_a  = group_row_lookup({prefix_0f_nf, k1q_pre_b0_q}, k1q_pre_lo_n) ^ grprow_x;
`Z486_KEEP_NODE wire [9:0] group_rom_addr_a2 = group_row_lookup({prefix_0f_ln, k1q_pre_b0_r}, k1q_pre_lo_r) ^ grprow_x;
`Z486_KEEP_NODE wire [9:0] group_rom_addr_b  = group_row_lookup({1'b0, k1q_early_fl[7:0]},
                                                                {k1q_early_fl[13:11], (k1q_early_fl[15:14] != 2'b11)}) ^ grprow_x;
`Z486_BLOCK_RAM reg [4*ENTRY_SLOT_BITS-1:0] group_entry_rom [0:1023];
initial $readmemh("pla_group_row.hex", group_entry_rom);
// P2i Lab (grpsrc): the same image, read at the fill byte's address.
`Z486_BLOCK_RAM reg [4*ENTRY_SLOT_BITS-1:0] group_entry_rom2 [0:1023];
initial $readmemh("pla_group_row.hex", group_entry_rom2);
reg [4*ENTRY_SLOT_BITS-1:0] group_rom_qa;
reg [4*ENTRY_SLOT_BITS-1:0] group_rom_qa2;
reg [4*ENTRY_SLOT_BITS-1:0] group_rom_qb;
always_ff @(posedge clk) begin
    group_rom_qa <= group_entry_rom[group_rom_addr_a];
    group_rom_qa2 <= group_entry_rom2[group_rom_addr_a2];
    group_rom_qb <= group_entry_rom[group_rom_addr_b];
end
// synthesis translate_off
// (d1stay) the second level's former single read, at the same place
reg [4*ENTRY_SLOT_BITS-1:0] group_rom_q;
always_ff @(posedge clk)
    group_rom_q <= group_entry_rom[group_row_lookup({prefix_0f_early, k1q_early[7:0]}, {k1q_early[13:11], (k1q_early[15:14] != 2'b11)}) ^ grprow_x];
reg [4*ENTRY_SLOT_BITS-1:0] p2i_ed_ehold_r;
reg [4*ENTRY_SLOT_BITS-1:0] p2i_ed_ghold_r;
reg        entry_rom_use_q_r;
// synthesis translate_on

reg [4*ENTRY_SLOT_BITS-1:0] entry_rom_hold_r;
reg [4*ENTRY_SLOT_BITS-1:0] group_rom_hold_r;
// P2i Lab: q_flush || (k1p_adv == k1p_preread_adv), with the compare written as the exact
// identity !k1p_hold_req || i_issue (see k1p_hold_req below): no 4-bit compare of the two
// advances, and i_issue enters at the last level instead of through d1_handoff.
// P2i Lab (entdup): the select of the next cycle's words, one copy for each level: 0 the queue's, 1 the line's that comes (romln: at a flush the
// target's), 2 the flush's, 3 the held ones.
// P2i Lab (d1stay): D1 goes on: the next instruction's words, the queue's or the line's; it waits for bytes: with none in view the line's, with one the queue's
// again (the ModR/M byte may come), with two the ones it has.
`Z486_KEEP_NODE wire [1:0] pick_nf = (k1p_pre_one || k1p_pre_hand || k1q_blk) ? {1'b0, k1q_pre_b0_f} :
                                     k1q_none ? ((d1stay_break_sim == 3'd6) ? 2'd0 : 2'd1) : (k1q_few && (d1stay_break_sim != 3'd5)) ? 2'd0 : 2'd3;
`Z486_KEEP_NODE wire [1:0] entry_pick_n = {q_flush ? !k1q_pre_fl : (pick_nf[1] || (k1p_hold_req && !i_issue)),
                                           q_flush ? k1q_pre_fl : (pick_nf[0] || (k1p_hold_req && !i_issue))};
`Z486_KEEP_NODE wire [1:0] group_pick_n = {q_flush ? !k1q_pre_fl : (pick_nf[1] || (k1p_hold_req && !i_issue)),
                                           q_flush ? k1q_pre_fl : (pick_nf[0] || (k1p_hold_req && !i_issue))};
`Z486_KEEP reg [1:0] entry_pick_r;
`Z486_KEEP reg [1:0] group_pick_r;
wire [1:0] entdup_pk_e = ((entdup_break_sim == 2'd1) && (entry_pick_r == 2'd1)) || ((entdup_break_sim == 2'd2) && (entry_pick_r == 2'd2)) ? 2'd0 : entry_pick_r;
wire [1:0] entdup_pk_g = ((entdup_break_sim == 2'd1) && (group_pick_r == 2'd1)) || ((entdup_break_sim == 2'd2) && (group_pick_r == 2'd2)) ? 2'd0 : group_pick_r;
// (romln) nobody may read the two words in a clock without a byte in view (port A2 may have stood at another place then), nor the second level's with one
// byte in view (its row depends on the next one). To show it the simulators put pseudo-random bits on them in these clocks, the same ones in every run
// (+p2i_romln_plain, simulation only: without them).
logic [31:0] romln_junk = 32'd0;
// synthesis translate_off
logic romln_plain = 1'b0;
initial if ($test$plusargs("p2i_romln_plain")) romln_plain = 1'b1;
always @(posedge clk) romln_junk <= romln_plain ? 32'd0 : {romln_junk[30:0], ~(romln_junk[31] ^ romln_junk[21] ^ romln_junk[1] ^ romln_junk[0])};
// synthesis translate_on
wire [4*ENTRY_SLOT_BITS-1:0] romln_je = {4{romln_junk[ENTRY_SLOT_BITS-1:0]}} & {(4*ENTRY_SLOT_BITS){k1q_avail == 6'd0}};
wire [4*ENTRY_SLOT_BITS-1:0] romln_jg = {4{romln_junk[ENTRY_SLOT_BITS-1:0]}} & {(4*ENTRY_SLOT_BITS){k1q_avail <= 6'd1}};
wire [4*ENTRY_SLOT_BITS-1:0] entry_rom_current = (entdup_pk_e[1] ? (entdup_pk_e[0] ? entry_rom_hold_r : entry_rom_qb)
                                                                 : (entdup_pk_e[0] ? entry_rom_qa2 : entry_rom_qa)) ^ romln_je;
wire [4*ENTRY_SLOT_BITS-1:0] group_rom_current = (entdup_pk_g[1] ? (entdup_pk_g[0] ? group_rom_hold_r : group_rom_qb)
                                                                 : (entdup_pk_g[0] ? group_rom_qa2 : group_rom_qa)) ^ romln_jg;
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        entry_rom_hold_r <= '0;
        group_rom_hold_r <= '0;
        entry_pick_r <= 2'd3;
        group_pick_r <= 2'd3;
    end else begin
        entry_rom_hold_r <= entry_rom_current;
        group_rom_hold_r <= group_rom_current;
        entry_pick_r <= entry_pick_n;
        group_pick_r <= group_pick_n;
    end
end
// synthesis translate_off
// P2I ENTDUP: the words are those of the former single read, its select and its held words
wire       entry_rom_use_q_next = q_flush || !k1p_hold_req || i_issue;
longint p2i_ed_n [0:3] = '{default: 0};
longint p2i_ed_g = 0;
wire [6:0]  p2i_ed_gd = pla_group_lookup({data32, opcode, pe_enable, prefix_0f});           // (d1stay) D1's opcode has a second level
wire [11:0] p2i_ed_gc = pla_control_opcode_lookup(prefix_0f, opcode);
wire        p2i_ed_grp = p2i_ed_gd[6] && p2i_ed_gc[2] && !p2i_ed_gc[0];
wire [4*ENTRY_SLOT_BITS-1:0] p2i_ed_eold = (entry_rom_use_q_r ? entry_rom_q : p2i_ed_ehold_r) ^ romln_je;       // (romln: with the same random bits)
wire [4*ENTRY_SLOT_BITS-1:0] p2i_ed_gold = (entry_rom_use_q_r ? group_rom_q : p2i_ed_ghold_r) ^ romln_jg;
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        p2i_ed_ehold_r <= '0;
        p2i_ed_ghold_r <= '0;
        entry_rom_use_q_r <= 1'b0;
    end else begin
        p2i_ed_ehold_r <= p2i_ed_eold;
        p2i_ed_ghold_r <= p2i_ed_gold;
        entry_rom_use_q_r <= entry_rom_use_q_next;  // P2i Lab: the same value (see above)
    end
end
// (romln) in a clock without a byte in view nobody reads the words, and none of them is held: port A2 may have stood at another place
wire p2i_rl_no = (entry_pick_n == 2'd1) && (k1q_pre_tgt != q_flush);                       // (d1stay) port A2 is picked, and stands where no byte comes in view
reg p2i_rl_no_r = 1'b0;
always @(posedge clk) begin
    p2i_rl_no_r <= reset_n && p2i_rl_no;
    if (reset_n && p2i_rl_no_r && (k1q_avail != 6'd0))
        $fatal(1, "P2I ROMLN MISMATCH: %0d bytes in view, their words read at another place", k1q_avail);
end
always @(posedge clk)
    if (reset_n && (k1q_avail != 6'd0) && (^{p2i_ed_eold, p2i_ed_gold} !== 1'bx)) begin        // (romln: with a byte in view)
        // (d1stay: the second level's word with its two bytes in view, for an opcode that has one: a row of another byte is held as it was read)
        if ((entry_rom_current !== p2i_ed_eold) || ((k1q_avail >= 6'd2) && p2i_ed_grp && (group_rom_current !== p2i_ed_gold)))
            $fatal(1, "P2I ENTDUP MISMATCH: entry word %h before %h, group word %h before %h (select %0d %0d, read before %b; %02x %02x, %0d bytes in view)",
                   entry_rom_current, p2i_ed_eold, group_rom_current, p2i_ed_gold, entry_pick_r, group_pick_r, entry_rom_use_q_r, opcode, modrm, k1q_avail);
        if ((k1q_avail >= 6'd2) && p2i_ed_grp) p2i_ed_g <= p2i_ed_g + 1;
        p2i_ed_n[entry_pick_r] <= p2i_ed_n[entry_pick_r] + 1;
    end
final $display("[decoder] entdup coverage: words from the queue %0d, the fill %0d, the flush %0d, held %0d; of the second level %0d", p2i_ed_n[0], p2i_ed_n[1], p2i_ed_n[2], p2i_ed_n[3], p2i_ed_g);
// synthesis translate_on
// An explicit 4:1 select: a variable part-select with a non-power-of-two
// stride synthesizes as a shifter.
always_comb begin
    unique case ({data32, pe_enable})
        2'd0: entry_rom_sel = entry_rom_current[0*ENTRY_SLOT_BITS +: ENTRY_SLOT_BITS];
        2'd1: entry_rom_sel = entry_rom_current[1*ENTRY_SLOT_BITS +: ENTRY_SLOT_BITS];
        2'd2: entry_rom_sel = entry_rom_current[2*ENTRY_SLOT_BITS +: ENTRY_SLOT_BITS];
        default: entry_rom_sel = entry_rom_current[3*ENTRY_SLOT_BITS +: ENTRY_SLOT_BITS];
    endcase
    unique case ({data32, pe_enable})
        2'd0: group_rom_sel = group_rom_current[0*ENTRY_SLOT_BITS +: ENTRY_SLOT_BITS];
        2'd1: group_rom_sel = group_rom_current[1*ENTRY_SLOT_BITS +: ENTRY_SLOT_BITS];
        2'd2: group_rom_sel = group_rom_current[2*ENTRY_SLOT_BITS +: ENTRY_SLOT_BITS];
        default: group_rom_sel = group_rom_current[3*ENTRY_SLOT_BITS +: ENTRY_SLOT_BITS];
    endcase
end


decoder_work_t handoff_work;
always_comb begin
    handoff_work = struct_work.need_sib ? capture_sib(struct_work, sib_b)
                                        : struct_work;
end
logic          eadis_break_sim = 1'b0;             // P2i Lab (eadis, below)
// P2i Lab (hasmod, timing only, both cores, 2026-12-24): WHETHER D1'S OPCODE HAS A ModR/M BYTE, from the gates of the length (len2g, below): the layout table said it
// four gates behind the window's far registers, in front of 131 readers (the address's and the operands' registers, the literals' places, D2's class). It is the
// length's own statement (lg_p[0]) and MOV with CRn, DRn and TRn, whose length has no address in it. Two kept nodes, one for the address unit (ear_on).
// A prefix byte counts as without: D1 hands nothing over then. Check "P2I HASMOD" (simulation): the layout table's statement.
// +p2i_hasmod_break=N (simulation only, broken versions for it): 1, MOV CRn has none; 2, for the address unit alone.
logic [1:0] hasmod_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_hasmod_break=%d", hasmod_break_sim)) hasmod_break_sim = 2'd0;
// synthesis translate_on
wire           d1_crmov = prefix_0f && (opcode[7:3] == 5'b00100) && !(opcode[2] && opcode[0]) && !crmod_off_sim;         // 0F 20-26 (crmod; eadis, litoff)
// synthesis translate_off
initial if ($test$plusargs("p2i_eadis_break")) eadis_break_sim = 1'b1;
// synthesis translate_on
decoder_work_t handoff_d2;
// P2i Lab (ppe, timing only, both cores, 2026-12-29): POP r/m with ESP as the base of its address, straight from the window's bytes (8F with a SIB byte whose base is ESP); it
// came through the instruction's whole structure, into the address unit's selects (-5.17 ns at 110 MHz). Check "P2I PPE" (below). +p2i_ppe_break (simulation only, a broken
// version for it): the SIB byte's base is not looked at.
logic ppe_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ppe_break")) ppe_break_sim = 1'b1;
// synthesis translate_on
wire  ppe_w = !prefix_0f && (opcode == 8'h8F) && addr32 && (modrm[7:6] != 2'b11) && (modrm[2:0] == 3'b100) && ((sib_b[2:0] == 3'b100) || ppe_break_sim);
always_comb begin
    handoff_d2 = handoff_work;
    handoff_d2.entry.ea_uses_post_pop_esp = ppe_w;                                                     // (ppe)
    // Resolve the direct ALU memory-load class in D1. Re-decoding opcode and
    // ModR/M from i_bus put this classification in series with VIPT hit
    // resolution and same-edge chained issue on the microcode-ROM address path.
    handoff_d2.entry.vipt_alu = !handoff_work.entry.has_0f &&
        (handoff_work.entry.opcode[7:6] == 2'b00) &&
        !handoff_work.entry.opcode[2] && handoff_work.entry.opcode[1] &&
        handoff_work.entry.has_modrm &&
        (handoff_work.entry.modrm[7:6] != 2'b11) &&
        (handoff_work.entry.opcode[5:3] != 3'b111);
    // P2i Lab (cmpd): the Fast core (P2I_CORE_FAST) also takes CMP and TEST with a memory operand
    // on the direct ALU-load path: CMP r,[m] (3A/3B), CMP [m],r (38/39), TEST [m],r (84/85),
    // CMP [m],imm (80/81/83 /7), TEST [m],imm (F6/F7 /0). They write no register (data_unit keeps
    // their flags only); their register (always ModR/M.reg) stays the token's destination, so the
    // interlocks of an ALU load protect it; a word / dword one in SP / ESP keeps the ROM recipe
    // (a load write-back into ESP would forward its data as the stack pointer). The other cores
    // keep these forms on their ROM recipes (0x02C / 0x031 / 0x035).
    handoff_d2.entry.vipt_cmpf = 1'b0;
    handoff_d2.entry.vipt_rev = 1'b0;
    handoff_d2.entry.vipt_imm = 1'b0;
    handoff_d2.entry.vipt_srcreg = 1'b0;
    handoff_d2.entry.vipt_st = 1'b0;                                                                   // P2i Lab (rmw1)
    handoff_d2.entry.vipt_kcf = 1'b0;
`ifdef P2I_CORE_FAST
    begin : cmpd_class
        logic [7:0] o;
        logic       mem, cmp_reg, test_reg, cmp_imm, test_imm, reg_esp, st_reg, st_imm, st_inc;
        o = handoff_work.entry.opcode;
        mem = !handoff_work.entry.has_0f && handoff_work.entry.has_modrm &&
              (handoff_work.entry.modrm[7:6] != 2'b11);
        cmp_reg  = mem && (o[7:2] == 6'b001110);                          // 38 39 3A 3B
        test_reg = mem && (o[7:1] == 7'b1000010);                         // 84 85
        cmp_imm  = mem && ((o == 8'h80) || (o == 8'h81) || (o == 8'h83)) &&
                   (handoff_work.entry.modrm[5:3] == 3'b111);
        test_imm = mem && (o[7:1] == 7'b1111011) &&                       // F6 F7 /0
                   (handoff_work.entry.modrm[5:3] == 3'b000);
        reg_esp  = o[0] && (handoff_work.entry.modrm[5:3] == 3'd4);
        handoff_d2.entry.vipt_cmpf = ((cmp_reg || test_reg) && !reg_esp) || cmp_imm || test_imm;
        handoff_d2.entry.vipt_rev = (cmp_reg && !o[1] && !reg_esp) || cmp_imm;
        handoff_d2.entry.vipt_imm = cmp_imm || test_imm;
        handoff_d2.entry.vipt_srcreg = ((cmp_reg && !o[1]) || test_reg) && !reg_esp;
        if (handoff_d2.entry.vipt_cmpf)
            handoff_d2.entry.vipt_alu = 1'b1;
        // P2i Lab (rmw1): ADD OR AND SUB XOR [m],r and [m],imm, INC and DEC [m] in the same way: memory first, and their result goes back. Not vipt_alu: that they go so
        // is decided in D2 (data_access.sv, d2_cand_st: a segment that may be written); else they stay what they were (RECIPE_ACTION_RMW_FAST). ADC, SBB, NOT, NEG: always.
        st_reg = mem && (o[7:6] == 2'b00) && (o[2:1] == 2'b00) && (o[5:3] != 3'b111) && (o[5:4] != 2'b01) && !reg_esp;             // 00 01 08 09 20 21 28 29 30 31
        st_imm = mem && ((o == 8'h80) || (o == 8'h81) || (o == 8'h83)) &&
                 (handoff_work.entry.modrm[5:3] != 3'b111) && (handoff_work.entry.modrm[5:4] != 2'b01);
        st_inc = mem && (o[7:1] == 7'b1111111) && (handoff_work.entry.modrm[5:4] == 2'b00);
        handoff_d2.entry.vipt_st = st_reg || st_imm || st_inc;
        handoff_d2.entry.vipt_kcf = st_inc;
        if (st_reg || st_imm || st_inc) begin
            handoff_d2.entry.vipt_rev = 1'b1;
            handoff_d2.entry.vipt_imm = st_imm || st_inc;
            handoff_d2.entry.vipt_srcreg = st_reg;
        end
    end
`endif
    // The recipe hazard mask is derived from this registered structural entry
    // during D2. Keeping it out of D1 avoids serializing entry-PLA decode and
    // mask generation on the raw-window-to-skeleton path.
    handoff_d2.entry.recipe_gpr_read_mask = 8'h00;
    {handoff_d2.entry.ea_index_onehot, handoff_d2.entry.ea_base_onehot} =
        dec_ea_onehots(handoff_work.entry);
`ifdef P2I_CORE_FAST
    // P2i Lab (loop1): the count register is read in D2 as an address's base register is, with its interlocks
    if (handoff_work.entry.loop1)
        handoff_d2.entry.ea_base_onehot = 8'h02;
`endif
    // P2i Lab (lods3): LODS reads [(E)SI] at the issue
    if (!handoff_work.entry.has_0f && (handoff_work.entry.opcode[7:1] == 7'b1010110)) begin
        handoff_d2.entry.ea_base_onehot = 8'h40;
        handoff_d2.entry.ind_is_ea = 1'b1;                                     // (the first level page table is asked for this address)
    end
    // Match the i486 complex-EA rule: a displacement on an address that also
    // reads base and index requires a second D2 addition cycle. POP r/m may
    // add a synthetic post-pop ESP displacement even when none was encoded.
    // P2i Lab (eadis, timing only, both cores, 2026-12-23): with a base and an index there is a displacement exactly when mod is 01 or 10 (the forms of
    // mod 00 that have one have no base), but for MOV with CRn, DRn and TRn, which has none whatever its mod says (crmod). It was read off the
    // literals' kinds, behind the opcode's table and the immediate's size.
    // Check "P2I EADIS" (simulation). +p2i_eadis_break=1 (simulation only, a broken version for it): the long displacement is not seen.
    handoff_d2.entry.ea_complex =
        (|handoff_d2.entry.ea_base_onehot) &&
        (|handoff_d2.entry.ea_index_onehot) &&
        (((modrm[7] ? (!modrm[6] && !eadis_break_sim) : modrm[6]) && !d1_crmov) || ppe_w);             // (ppe)
    handoff_d2.entry.mem_seg = handoff_work.entry.stack_op ? SEG_SS :
        apply_seg_override_type(
            calc_default_seg_type(handoff_work.entry.modrm,
                                  handoff_work.entry.sib,
                                  handoff_work.entry.has_sib,
                                  handoff_work.entry.addr32),
            handoff_work.entry.seg);
    handoff_d2.fields_fit = (handoff_work.lit2_kind == LIT_NONE) ||
        ({1'b0, handoff_work.lit1_size} + {1'b0, handoff_work.lit2_size} <= 4'd4);
end
// synthesis translate_off
int p2i_ppe_n = 0;
always @(posedge clk) if (reset_n && (d1_handoff || d1_preread_handoff) && (^{handoff_work.entry.ea_uses_post_pop_esp, ppe_w} !== 1'bx)) begin
    if (ppe_w !== handoff_work.entry.ea_uses_post_pop_esp)
        $fatal(1, "P2I PPE MISMATCH: %02x %02x %02x is a POP on ESP %b, before %b", opcode, modrm, sib_b, ppe_w, handoff_work.entry.ea_uses_post_pop_esp);
    if (ppe_w) p2i_ppe_n <= p2i_ppe_n + 1;
end
final $display("[decoder] ppe coverage: POPs on ESP %0d", p2i_ppe_n);
// synthesis translate_on
// synthesis translate_off
// P2I EADIS
wire p2i_eadis_ref = (|handoff_d2.entry.ea_base_onehot) && (|handoff_d2.entry.ea_index_onehot) &&
                     ((handoff_work.lit1_kind == LIT_DISP) || (handoff_work.lit2_kind == LIT_DISP) || handoff_work.entry.ea_uses_post_pop_esp);
always @(posedge clk) if (reset_n && (d1_handoff || d1_preread_handoff) && (^{p2i_eadis_ref, handoff_d2.entry.ea_complex} !== 1'bx) &&
                          (handoff_d2.entry.ea_complex !== p2i_eadis_ref))
    $fatal(1, "P2I EADIS MISMATCH: %02x %02x %02x has an address of three terms %b, by its literals %b", opcode, modrm, sib_b, handoff_d2.entry.ea_complex, p2i_eadis_ref);
// synthesis translate_on
// First literal byte, as an offset from the POP cursor (prefix bytes are
// not popped until D2 completes): total length minus the literal bytes.
// P2i Lab (litoff, timing only, both cores, 2026-12-23): that is what stands in front of them: the prefix bytes, the opcode, the ModR/M byte, the SIB
// byte. The three sums from the registers stand side by side, the window's bytes only pick one. Behind them were the literals' sizes from the
// opcode's table, their sum, and the length less that. Check "P2I LITOFF" (simulation), for every instruction handed on.
// +p2i_litoff_break=N (simulation only, broken versions for it): 1, the SIB byte is not counted; 2, nor is the 0F byte.
logic [1:0] litoff_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_litoff_break=%d", litoff_break_sim)) litoff_break_sim = 2'd0;
// synthesis translate_on
wire        lo_mr  = d1_hm;                                                                       // has_modrm (hasmod)
wire        lo_two = lo_mr || njcc_row;                                                           // ...or a pair 0F 8x in one clock (njcc)
wire        lo_sib = lo_mr && addr32 && (modrm[7:6] != 2'b11) && (modrm[2:0] == 3'b100) && (litoff_break_sim != 2'd1) &&
                     !d1_crmov;                                                                   // (crmod)
wire [4:0]  lo_pfx = {1'b0, prefix_count} + ((prefix_0f && (litoff_break_sim != 2'd2)) ? 5'd1 : 5'd0);
wire [4:0]  lo_s1  = lo_pfx + 5'd1;
wire [4:0]  lo_s2  = lo_pfx + 5'd2;
wire [4:0]  lo_s3  = lo_pfx + 5'd3;
wire [4:0] handoff_lit_off = lo_sib ? lo_s3 : lo_two ? lo_s2 : lo_s1;
// synthesis translate_off
wire [4:0] p2i_lo_ref = handoff_work.entry.length -
                             ({2'b00, handoff_work.lit1_size} +
                              {2'b00, handoff_work.lit2_size});
always @(posedge clk) if (reset_n && (d1_handoff || d1_preread_handoff) && (^{p2i_lo_ref, handoff_lit_off} !== 1'bx) &&
                          ((handoff_lit_off !== p2i_lo_ref) || (handoff_raw_lit_off !== handoff_raw_lit_off_w[1:0])))
    $fatal(1, "P2I LITOFF MISMATCH: the literals of %02x %02x begin at byte %0d, in the window at %0d, by the sizes at %0d and %0d", opcode, modrm, handoff_lit_off,
           handoff_raw_lit_off, p2i_lo_ref, handoff_raw_lit_off_w);
// synthesis translate_on
// synthesis translate_off
// P2I LEN15: an instruction has bit 4 of its length exactly when D1 took more than 15 bytes for it; after 15 bytes D1 asks for two more at most
int p2i_len_n = 0;
longint p2i_len15_n = 0;
// D1 took 15 bytes and the opcode is still to come: the instruction is too long, and the tables may have been read without its 0F flag
wire    p2i_pfx16 = (p2i_len_n >= 15) && !len15_off_sim && (len15_break_sim != 2'd2);
`ifdef P2I_CORE_FAST
assign  p2i_als_skip = p2i_pfx16;
`endif
always @(posedge clk) begin
    if (reset_n && !q_flush && !len15_off_sim && (len15_break_sim == 2'd0) && (p2i_len_n >= 15) && !k1q_blk && (consume_prefix || consume_0f || struct_work.need_sib))      // (pfxh: a byte to give back is still counted)
        $fatal(1, "P2I LEN15 MISMATCH: %0d bytes taken, then a prefix byte %b, 0F %b, a SIB byte %b", p2i_len_n, consume_prefix, consume_0f, struct_work.need_sib);
    if (!reset_n || q_flush) p2i_len_n <= 0;
    else if (d1_handoff) begin
        p2i_len_n <= k1q_pfh ? 1 : 0;                     // (pfxh)
        if (!len15_off_sim && (len15_break_sim == 2'd0) &&
            (((p2i_len_n + int'(struct_work.adv_len)) > 15) !== handoff_work.entry.length[4]))
            $fatal(1, "P2I LEN15 MISMATCH: %0d bytes and %0d, length %0d", p2i_len_n, struct_work.adv_len, handoff_work.entry.length);
        if (handoff_work.entry.length[4]) p2i_len15_n <= p2i_len15_n + 1;
    end else if (consume_prefix || consume_0f) p2i_len_n <= p2i_len_n + (k1q_pfh ? 2 : 1);
    else if (k1q_pfu) p2i_len_n <= p2i_len_n - 1;
end
final if (p2i_len15_n != 0) $display("[decoder] len15 coverage: %0d instructions of more than 15 bytes handed off", p2i_len15_n);
// synthesis translate_on
// D1 cursor advance at handoff: the whole REST of the instruction (struct
// bytes AND the literal bytes D2 will capture), so the cursor lands on the
// next instruction's first byte.  It may pass not-yet-fetched literal
// bytes; k1q_avail clamps to 0 in that case and D1 waits for the fill.
// Prefix and 0F bytes took their own D1 clocks and already advanced the
// cursor, so the advance is the body length alone, as code control 36
// advances K1P (US5293592). No prefix arithmetic sits in the K1Q loop.
// The SIB byte's length term is part of D1's two-table length (adv_len).
wire [4:0] handoff_adv = struct_work.adv_len;
// Relative to the registered raw D1 window, the first literal follows only
// opcode/ModR/M/SIB.
// synthesis translate_off
wire [4:0] handoff_raw_lit_off_w = handoff_work.body_len -                                                          // (litoff: for the checks)
                                   ({2'b00, handoff_work.lit1_size} +
                                    {2'b00, handoff_work.lit2_size});
always @(posedge clk)
    if (reset_n && (d1_handoff || d1_preread_handoff) &&
        (handoff_work.entry.length !=
         handoff_work.body_len + {1'b0, prefix_count} + (prefix_0f ? 5'd1 : 5'd0)))
        $fatal(1, "D1 body length %0d + prefixes disagrees with length %0d",
               handoff_work.body_len, handoff_work.entry.length);
always @(posedge clk)
    if (reset_n && (d1_handoff || d1_preread_handoff) &&
        (handoff_adv != handoff_work.body_len))
        $fatal(1, "D1 cursor advance %0d disagrees with the captured length %0d",
               handoff_adv, handoff_work.body_len);
// synthesis translate_on
wire [1:0] handoff_raw_lit_off = lo_sib ? 2'd3 : lo_two ? 2'd2 : 2'd1;                                               // P2i Lab (litoff)

// The entry PLA result is valid during D1 handoff, one cycle before the
// registered skeleton completes D2. It directly launches an empty D2 pipe.
wire [3:0] handoff_lit_size = {1'b0, handoff_work.lit1_size} +
                              {1'b0, handoff_work.lit2_size};
// P2i Lab: handoff_one_d2 (the literal-fit test AND k1q_avail >= handoff_adv) is gone: its
// only reader, decq_has_jmp_call, no longer needs the fit half. The old expression is kept in
// the "P2I JMPCALL" simulation check after decq_has_jmp_call.
// P2i Lab (rawend, timing only, 2026-12-17): the literals end with the instruction (body_len), or, when the two do not fit into four
// bytes together, the first one ends where the second begins. Whether the window reaches byte n is known for each n from the
// window's count alone (raw_ge, registers): the end only picks one of them. It was the start of the literals (a subtraction) plus
// their size (an addition), compared with the count. Check "P2I RAWEND". +p2i_rawend_break=N (simulation only, broken versions for
// it): 1, the second literal is always waited for; 2, never.
logic [1:0] rawend_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_rawend_break=%d", rawend_break_sim)) rawend_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [15:0] raw_ge = {k1q_avail >= 6'd15, k1q_avail >= 6'd14, k1q_avail >= 6'd13, k1q_avail >= 6'd12,
                                      k1q_avail >= 6'd11, k1q_avail >= 6'd10, k1q_avail >= 6'd9, k1q_avail >= 6'd8,
                                      k1q_avail >= 6'd7, k1q_avail >= 6'd6, k1q_avail >= 6'd5, k1q_avail >= 6'd4,
                                      k1q_avail >= 6'd3, k1q_avail >= 6'd2, k1q_avail >= 6'd1, 1'b1};
// synthesis translate_off
wire [3:0] advsum_opc = d1_length_lookup(prefix_0f, opcode, data32, addr32, modrm[5] | modrm[4]) | crmod_was; // (advsum, below; len2g: for its check)
// synthesis translate_on
wire       raw_fit  = (handoff_work.lit2_kind == LIT_NONE) || (handoff_lit_size <= 4'd4) || (rawend_break_sim == 2'd1);
wire [3:0] raw_end2 = handoff_work.body_len[3:0] - {1'b0, handoff_work.lit2_size};
// P2i Lab (rawe2, timing only, 2026-12-20): two literals of more than four bytes are a displacement and an immediate behind a ModR/M
// byte, or a far pointer of six bytes: the first one ends after the opcode, the ModR/M byte and what this byte counts (SIB byte,
// displacement: k1p_pre_hb), or at byte 5. It was the length less the second one's size, which comes late, behind a subtraction.
// Check "P2I RAWEND" as before. +p2i_rawe2_break (simulation only, a broken version for it): a far pointer's place for both.
logic       rawe2_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rawe2_break")) rawe2_break_sim = 1'b1;
// synthesis translate_on
wire [7:0] raw_ge2  = raw_ge[9:2];
`Z486_KEEP_NODE wire raw_v2 = ((k1p_lp[0] || k1p_lp[12]) && !rawe2_break_sim) ? raw_ge2[k1p_lp[11:9]] : raw_ge[5];                  // (len2g)
wire handoff_raw_valid = (raw_fit && (rawend_break_sim != 2'd2)) ? raw_ge[handoff_work.body_len[3:0]] : raw_v2;
// synthesis translate_off
wire [3:0] p2i_re_need = (handoff_work.lit2_kind == LIT_NONE || handoff_lit_size <= 4'd4) ? handoff_lit_size
                                                                                          : {1'b0, handoff_work.lit1_size};
wire [5:0] p2i_re_end  = {1'b0, handoff_raw_lit_off_w} + {2'b00, p2i_re_need};
always @(posedge clk)
    if (reset_n && d1_handoff && !q_flush && (handoff_raw_valid !== (k1q_avail >= p2i_re_end)))
        $fatal(1, "P2I RAWEND MISMATCH: literals in the window %b, they end at %0d of %0d (length %0d, %0d + %0d)", handoff_raw_valid,
               p2i_re_end, k1q_avail, handoff_work.body_len, handoff_work.lit1_size, handoff_work.lit2_size);
// synthesis translate_on
// Launch the synchronous ROM as soon as structural decode owns an empty D2.
// D2 holds the returned word while late or second literals are captured.
assign d1_issue_direct = d1_handoff && !skel_v;
always_comb begin
    d1_issue_entry = handoff_d2.entry;
end

// TIMING: no !q_flush in the advance/pop legs. q_flush carries the deep uc_exec/mem-block cone
assign k1p_adv = (consume_prefix || consume_0f) ? 4'd1 :
                d1_handoff ? handoff_adv[3:0] :
                4'd0;
assign k1p_preread_adv = (consume_prefix || consume_0f) ? 4'd1 :
                        d1_preread_handoff ? handoff_adv[3:0] :
                        4'd0;
// P2i Lab (presel): its three cases (the prefetch forms the position for each and selects last)
assign k1p_pre_one = consume_prefix || consume_0f;
assign k1p_pre_hand = d1_preread_handoff;
assign k1p_pre_hadv = handoff_adv[3:0];
// P2i Lab (advsum, timing only, 2026-12-17): the two table lookups that adv_len adds (build_struct_work), not added: the
// prefetch adds both to its cursor in one step. The position of the next instruction waited for two additions, one behind
// the other, on the way from the D1 window to the decode ROMs' addresses. Check: PRESEL (prefetch.sv).
// P2i Lab (len2g, timing only, both cores, 2026-12-24): THE LENGTH IN TWO GATES. The table's four bits were three gates behind D1's window (registers with 100
// to 150 readers, 1 ns away), in front of the next instruction's place, of its bytes, and of the decode ROMs' addresses. By hand, every bit is an OR of
// at most four terms, a term one gate behind the byte's upper half and one behind its lower half with two bits that say which rows it counts in: 36 kept
// gates (len2g_n), nine behind them (k1p_lp), which go into the gates that add the lengths to the cursor (prefetch.sv, ps_s, ps_t). They have the
// window's bits 18:0 from registers of their own (k1q_len). A prefix byte has no length: nobody asks then (k1p_one_raw). D1's other lengths are the same.
// Check "P2I LEN2G" (simulation): the two tables', in every clock; all 8192 cases were compared by a program too. +p2i_len2g_break=N (simulation only,
// broken versions for it): 1 to 36, that one of the gates gives the contrary.
logic [5:0] len2g_break_sim = 6'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_len2g_break=%d", len2g_break_sim)) len2g_break_sim = 6'd0;
// synthesis translate_on
`ifdef P2I_CORE_FAST
localparam logic P5_C7 = 1'b1;                                                      // P2i Lab (p5): 0F C7 has a ModR/M byte (the same inputs in both gates)
`else
localparam logic P5_C7 = 1'b0;
`endif
function automatic logic [35:0] len2g_n(input logic of, input logic [3:0] hi, input logic [3:0] lo, input logic [1:0] m54);     // the opcode, bits 5:4 of ModR/M
    logic       a, e8;
    logic [1:0] u;
    begin
        a  = (hi[3:2] == 2'b00);                                                    // 00-3F
        e8 = lo[3];
        u  = hi[3:2];
        // a ModR/M byte
        len2g_n[0]  = of ? (hi == 4'h9) || ((hi == 4'hB) && lo[2]) : (a && !lo[2]) || (hi == 4'h8) || ((hi == 4'hD) && !lo[2]);
        len2g_n[1]  = of ? (hi == 4'hB) && !e8 : (hi == 4'hD) && e8;
        len2g_n[2]  = of ? (hi == 4'h0) || (hi == 4'h1) || (hi == 4'hA) : (hi == 4'h6) || (hi == 4'hC);
        len2g_n[3]  = of ? (hi[3] ? (lo[2] || (lo[1:0] == 2'b11)) && (lo != 4'hE) : (lo[3:2] == 2'b00))
                         : (hi[3] ? !e8 && (lo[2] || !lo[1]) : !lo[2] && (e8 ? lo[0] : lo[1]));
        len2g_n[4]  = of ? (hi == 4'hB) || (hi == 4'hC) : (hi == 4'hF);
        len2g_n[5]  = of ? (hi[2] ? (lo[3:1] == 3'b000) || (P5_C7 && (lo == 4'h7)) : (lo[3:1] == 3'b101)) : (lo[2:1] == 2'b11);
        // bit 0 of the opcode's length is 0
        len2g_n[6]  = of ? (hi == 4'h9) || ((hi == 4'hB) && !e8)
                         : (hi == 4'h7) || (((hi == 4'hB) || (hi == 4'hE)) && !e8) || (((hi == 4'hD) || (hi == 4'h8)) && e8);
        len2g_n[7]  = of ? (hi == 4'hB) && lo[2] : (a && !lo[2]) || ((hi == 4'h8) && lo[2]) || ((hi == 4'hD) && !lo[2]);
        len2g_n[8]  = !of && (a || (hi == 4'h6) || (hi == 4'hA) || (hi == 4'hC));
        len2g_n[9]  = (u == 2'b00) ? (lo[2:0] == 3'd4) : (u == 2'b01) ? (lo == 4'h2) || (lo == 4'h3) || (lo == 4'h9) || (lo == 4'hA) :
                      (u == 2'b10) ? (lo == 4'h8) : (lo == 4'h4) || (lo == 4'h5) || (lo == 4'h7) || (lo == 4'h8) || (lo == 4'hD);
        len2g_n[10] = !of && ((hi == 4'h8) || (hi == 4'hD) || (hi == 4'hE) || (hi == 4'hF));
        len2g_n[11] = (hi[1:0] == 2'b00) ? (lo == 4'h1) : (hi[1:0] == 2'b01) ? (lo[3:1] == 3'b010) :
                      (hi[1:0] == 2'b10) ? (lo == 4'hB) : (lo == 4'h7) || (lo == 4'hE) || (lo == 4'hF);
        len2g_n[12] = of && ((hi == 4'h0) || (hi == 4'h1) || (hi == 4'h2) || (hi == 4'hA) || (hi == 4'hC));
        len2g_n[13] = hi[3] ? (hi[1] ? (lo == 4'h3) || (lo == 4'h5) || (lo == 4'h6) || (lo == 4'h7) || (lo == 4'hB) || (lo == 4'hD) || (lo == 4'hF) : (lo[3:1] == 3'b000) || (P5_C7 && (lo == 4'h7)))
                            : (hi[1] ? (lo <= 4'h4) || (lo == 4'h6) : (lo[3:2] == 2'b00));
        len2g_n[14] = of ? (hi == 4'hB) : (hi == 4'h0);
        len2g_n[15] = of ? (lo == 4'hB) : (lo == 4'hF);
        len2g_n[16] = !of && (hi == 4'hF);
        len2g_n[17] = (lo == 4'h6) && (m54 != 2'b00);
        // bit 2
        len2g_n[18] = of ? (hi == 4'h8) : (hi == 4'hB) && e8;
        len2g_n[19] = !of && (a || (hi == 4'h6) || (hi == 4'hA) || (hi == 4'hE));
        len2g_n[20] = (u == 2'b00) ? (lo[2:0] == 3'd5) : (u == 2'b01) ? (lo == 4'h8) : (u == 2'b10) ? (lo == 4'h9) : (lo[3:1] == 3'b100);
        len2g_n[21] = !of && ((hi == 4'h0) || (hi == 4'h6) || (hi == 4'h8) || (hi == 4'hC));
        len2g_n[22] = (u == 2'b00) ? (lo == 4'hF) : (u == 2'b01) ? (lo == 4'h9) : (u == 2'b10) ? (lo == 4'h1) : (lo == 4'h7) || (lo == 4'h8);
        len2g_n[23] = !of && ((hi == 4'h9) || (hi == 4'hE));
        len2g_n[24] = (lo == 4'hA);
        len2g_n[25] = (lo == 4'h7) && (m54 == 2'b00);
        len2g_n[26] = !of && (hi == 4'hA) && !e8;
        // bit 1
        len2g_n[27] = (u == 2'b01) ? (lo == 4'h9) : (u == 2'b10) ? (lo == 4'h1) : (u == 2'b11) && (lo == 4'h7);
        len2g_n[28] = !of && ((hi == 4'h7) || (((hi == 4'hB) || (hi == 4'hE)) && !e8));
        len2g_n[29] = (u == 2'b00) ? (lo[2:0] == 3'd5) : (u == 2'b01) ? (lo == 4'h8) : (u == 2'b10) ? (lo == 4'h9) : (lo[3:1] == 3'b100) || (lo == 4'hB);
        len2g_n[30] = !of && ((hi == 4'h0) || (hi == 4'h9) || (hi == 4'hE));
        len2g_n[31] = (u == 2'b00) ? (lo == 4'hF) : (u == 2'b10) ? (lo == 4'hA) : (u == 2'b11) && (lo[3:1] == 3'b101);
        len2g_n[32] = !of && (a || (hi == 4'h6) || (hi == 4'hA) || (hi == 4'hC) || (hi == 4'hD));
        len2g_n[33] = (u == 2'b00) ? (lo[2:0] == 3'd4) : (u == 2'b01) ? (lo == 4'hA) : (u == 2'b10) ? (lo[3:2] == 2'b00) || (lo == 4'h8) :
                      (lo == 4'h2) || (lo == 4'h4) || (lo == 4'h5) || (lo == 4'hA) || (lo == 4'hD);
        len2g_n[34] = of && (hi == 4'h2);
        len2g_n[35] = (lo <= 4'h4) || (lo == 4'h6);
    end
endfunction
wire [7:0] lg_op = k1q_len[7:0], lg_mr = k1q_len[15:8];
wire       lg_d  = code32_r ^ prefix_66, lg_a = code32_r ^ prefix_67;
`Z486_KEEP_NODE wire [35:0] lg_n;
assign lg_n = len2g_n(prefix_0f, lg_op[7:4], lg_op[3:0], lg_mr[5:4]) ^ ((len2g_break_sim == 6'd0) ? 36'd0 : (36'd1 << (len2g_break_sim - 6'd1)));
`Z486_KEEP_NODE wire [11:0] lg_p;
assign lg_p[0]  = lg_n[0] || lg_n[1] || (lg_n[2] && lg_n[3]) || (lg_n[4] && lg_n[5]);                      // a ModR/M byte
assign lg_p[1]  = lg_n[6] || lg_n[7] || (lg_n[8] && lg_n[9]) || (lg_n[10] && lg_n[11]);                    // bit 0 is the contrary of these two
assign lg_p[2]  = (lg_n[12] && lg_n[13]) || (lg_n[14] && lg_n[15]) || (lg_n[16] && lg_n[17]);
assign lg_p[3]  = (!lg_d && ((lg_n[21] && lg_n[27]) || (lg_n[16] && lg_n[25]))) || lg_n[28];               // bit 1 is the contrary of this with a ModR/M byte,
assign lg_p[4]  = lg_d ? (lg_n[30] && lg_n[31]) : (lg_n[18] || (lg_n[19] && lg_n[29]));                    //   and one of the three without
assign lg_p[5]  = (lg_n[32] && lg_n[33] && !(lg_a && lg_n[26])) || (lg_n[34] && lg_n[35]);
assign lg_p[6]  = (lg_d && (lg_n[18] || (lg_n[19] && lg_n[20]))) || (lg_n[23] && lg_n[24]);                // bit 2 is one of these
assign lg_p[7]  = (lg_n[21] && lg_n[22]) || (lg_n[16] && lg_n[25]);
assign lg_p[8]  = lg_a && lg_n[26] && !lg_op[2];
// what the ModR/M byte counts (a SIB byte and a displacement), if there is one
assign lg_p[9]  = lg_a ? ((lg_mr[7:6] == 2'b01) ? (lg_mr[2:0] != 3'd4) : !lg_mr[6] && (lg_mr[2:0] == 3'd4)) : (lg_mr[7:6] == 2'b01);
assign lg_p[10] = lg_a ? (lg_mr[7:6] == 2'b01) && (lg_mr[2:0] == 3'd4) : ((lg_mr[7:6] == 2'b00) && (lg_mr[2:0] == 3'd6)) || (lg_mr[7:6] == 2'b10);
`Z486_KEEP_NODE wire lg_t2 = lg_a && ((lg_mr[7:6] == 2'b10) || ((lg_mr[7:6] == 2'b00) && (lg_mr[2:0] == 3'd5)));
assign lg_p[11] = lg_t2 || (lg_a && (lg_mr[7:6] == 2'b00) && (lg_mr[2:0] == 3'd4) && (k1q_len[18:16] == 3'd5));
assign k1p_lp = {crmod_was[3], lg_p};
assign d1_hm  = lg_p[0] || (lg_n[34] && lg_n[35] && (hasmod_break_sim != 2'd1));                                                         // (hasmod)
assign k1p_pre_ha = {|lg_p[8:6], lg_p[0] ? !lg_p[3] : (|lg_p[5:3]), !(|lg_p[2:1])};
assign k1p_pre_hb = lg_p[11:9] & {3{lg_p[0] || crmod_was[3]}};
// synthesis translate_off
wire [2:0] p2i_lg_ha = advsum_opc[2:0];                                                                    // by the tables
wire [2:0] p2i_lg_hb = d1_modrm_length_lookup(addr32, modrm, sib_b[2:0]) & {3{advsum_opc[3]}};
longint p2i_lg_c = 0;
bit [511:0] p2i_lg_seen = '0;
always @(posedge clk) if (reset_n) begin
    if (k1q_len !== k1q[18:0])
        $fatal(1, "P2I LEN2G MISMATCH: the length's bytes %05x, the window's %05x", k1q_len, k1q[18:0]);
    if ((prefix_0f || !is_prefix(opcode)) && (P5_C7 || !prefix_0f || (opcode != 8'hC7)) && ({p2i_lg_ha, p2i_lg_hb, advsum_opc[3]} !== {k1p_pre_ha, k1p_pre_hb, k1p_lp[0] || k1p_lp[12]}))
        $fatal(1, "P2I LEN2G MISMATCH: %02x %02x %02x (0F %b, 32 bits %b %b) is %0d and %0d bytes long, by the table %0d and %0d", opcode, modrm, sib_b, prefix_0f, data32, addr32,
               k1p_pre_ha, k1p_pre_hb, p2i_lg_ha, p2i_lg_hb);
    if (d1_handoff && !q_flush) begin
        p2i_lg_c <= p2i_lg_c + 1;
        p2i_lg_seen[{prefix_0f, opcode}] <= 1'b1;
    end
end
final $display("[decoder] len2g coverage: lengths used %0d, of %0d different opcodes", p2i_lg_c, $countones(p2i_lg_seen));
// synthesis translate_on
// P2i Lab: D1 hands off structurally (no prefix or 0F byte, struct ready) while D2 is
// occupied, with a non-zero advance. Then k1p_preread_adv = handoff_adv[3:0], and k1p_adv is
// that only if D2 issues (d1_slot_ready = !skel_v || i_issue), else 0. In every other case the
// two advances are equal: both 1 for a prefix or 0F byte, both 0 when the struct is not ready,
// both handoff_adv[3:0] when D2 is empty or issues, and 0 = 0 when handoff_adv[3:0] is 0.
// So, for every input, (k1p_adv == k1p_preread_adv) == (!k1p_hold_req || i_issue).
// k1p_hold_req has no i_issue term: the prefetch's D1 window select and entry_rom_use_q_next
// take i_issue last.
assign k1p_hold_req = d1_preread_handoff && skel_v && (handoff_adv[3:0] != 4'd0);
// synthesis translate_off
// P2i Lab: K1QEQ check (decoder side), every clock edge out of reset: the entry-ROM select
// register's new input equals the old q_flush || (k1p_adv == k1p_preread_adv). A
// combinational identity on the current signals: testbench register writes cannot upset it.
always @(posedge clk)
    if (reset_n && (^{q_flush, k1p_adv, k1p_preread_adv, k1p_hold_req, i_issue} !== 1'bx) &&
        (entry_rom_use_q_next !== (q_flush || (k1p_adv == k1p_preread_adv))))
        $fatal(1, "P2I K1QEQ MISMATCH: entry ROM select %b old %b (flush %b hold_req %b issue %b adv %0d preread %0d)",
               entry_rom_use_q_next, q_flush || (k1p_adv == k1p_preread_adv), q_flush,
               k1p_hold_req, i_issue, k1p_adv, k1p_preread_adv);
// synthesis translate_on

//=============================================================================
// The skeleton register (D1 -> D2 pipeline boundary; Step 2's lookahead)
//=============================================================================

decoder_work_t skel;
iss_class_t    skel_cls;         // P2i Lab (d2pre): issue_class(skel.entry), z486_pkg.sv
logic [1:0]    d2pre_break_sim = 2'd0;   // +p2i_d2pre_break=1 (simulation only, a broken version): not loaded from a kept target
// synthesis translate_off
initial if (!$value$plusargs("p2i_d2pre_break=%d", d2pre_break_sim)) d2pre_break_sim = 2'd0;
// synthesis translate_on
assign         d2_cls = skel_cls;
reg [4:0]      skel_lit_off;
reg [31:0]     skel_raw_hi_r;    // upper half of the opcode-relative D1 window
reg [1:0]      skel_raw_lit_off_r;
reg [31:0]     skel_lit_r;       // shared low raw half or pop-relative literal
reg            skel_window_valid_r;
reg            skel_window_raw_r; // skel_lit_r is the low half of the D1 window
wire           head_v = skel_v;  // temporary trace compatibility alias

// The raw literal window registers on the D1 handoff edge.
wire incoming_capture = d1_handoff;

`ifdef P2I_CORE_FAST
//=============================================================================
// P2i Lab (dtc), the Fast core only, 2026-12-16: DECODED TARGETS
//
// A taken relative branch cost three clocks, as on the 486: its own, one in which D1 decodes the first
// instruction at the target (its bytes came with the flush, prefetch.sv TARGET LINES), one in which that
// instruction is in D2. Here the instruction at the target is kept as D1 gave it to D2, in a block RAM beside
// the target lines, read in the same clock at the same address: the flush that puts the line into the queue
// puts the instruction into D2, with its first microcode word (ROM port B), its address registers and its
// literals, and D1 behind it. It issues in the next clock: a taken branch costs two.
//
// - One entry for each half of a target line (dtc2, 2026-12-29; one for each line before: 512, linear bits 11:3): the place in the half (bits
//   2:0), CS.D and pe_enable as the instruction was decoded, where it ends, its decoded fields, its first literal window. Two targets in
//   one line threw each other out at every turn of a loop. Whether an entry counts stands in two small RAMs of a bit for each line, one for
//   the lower halves and one for the upper ones, so that a line that comes in ends both of its entries at once.
// - Kept: the first instruction after a flush that took its line from the target lines, when it lies whole in
//   that line, or in it and the next one of the same page, when the flush took both (dtx, 2026-12-20: 16 % of the targets in
//   Quake; a clock each). Not a relative branch (D2 would need its target line a clock before it can ask for it), nor a
//   MOV from or to CR / DR / TR (D1 sets its immediate itself). Nothing under the fast-off switch.
// - An entry is right as long as the target line of its index is the one it was decoded from. A line ended by
//   a store, a DMA write or a change of the address space gives no hit (dtc_hit); when a line comes in at that
//   index, the entry ends with it, unless it is the line that is kept there already (prefetch.sv tl_same: the
//   prefetch reads a loop's lines again at each turn).
// - The entry of an instruction across two lines (x) is right as long as both are the ones it was decoded from: it counts only
//   while both are kept (prefetch.sv tl_hit_t), and it ends when either comes in changed: that of the line in front in the clock
//   behind (dtc_clr, dtc_clr_i), so not in a read of that clock (dtx_kw).
// - The entry's place and mode are compared with the registered target; a RET's target has none (EIP comes
//   with its data, a clock later: nothing to win).
// Checked in simulation, "P2I DTC": (a) at each write the fields unpacked are those of D2; (b) at each use the
// bytes in the queue and the mode are those of the write, EIP is the target (z486.sv); (c) a line taken for the
// kept one is the same (prefetch.sv). Switches (simulation): +p2i_dtc_off; +p2i_dtc_break=N (broken versions for
// the tests): 1, a new line does not end the entry of its index; 2, the place in the line is not compared; 3,
// CS.D is not compared; 4, D1 goes on at the target, not behind its first instruction; 5, a line that was ended
// counts as kept when it comes in again.
typedef struct packed {
    logic        x;                     // P2i Lab (dtx): the instruction goes on in the next line
    logic [2:0]  t;                     // linear bits 2:0 of the target (dtc2: bit 3 is in the entry's address; whether it counts, beside)
    logic        d;                     // decoded with CS.D set
    logic        pe;                    //   and with pe_enable
    logic [4:0]  e;                     // t + the length
    logic [4:0]  lit_off;               // skel_lit_off
    logic [31:0] lit;                   // the first literal window
    lit_kind_t   k1;                    // decoder_work_t's literal plan
    lit_kind_t   k2;
    logic [2:0]  s1;
    logic [2:0]  s2;
    logic        x1;
    logic        x2;
    logic        m1;
    logic        fit;
    logic [7:0]  opcode;                // dec_entry_t's fields
    logic [7:0]  modrm;
    logic [7:0]  sib;
    logic        has_modrm;
    logic        has_sib;
    logic        has_0f;
    logic        has_rep;
    logic [3:0]  prefix_count;
    logic [11:0] entry_point;
    logic [1:0]  ucode_action;
    boundary_action_t boundary_action;
    logic        data32;
    logic        addr32;
    logic [1:0]  rep_lock;
    logic [2:0]  seg;
    logic [4:0]  length;
    logic        has_moffs;
    logic        vipt_alu;
    logic        vipt_cmpf;
    logic        vipt_rev;
    logic        vipt_imm;
    logic        vipt_srcreg;
    logic        vipt_st;
    logic        vipt_kcf;
    logic        sh1w;
    logic        shl1;
    logic        cmptest_is_cmp;
    logic        port_io;
    logic        ind_is_ea;
    logic [3:0]  branch_condition;
    repeat_kind_t repeat_kind;
    logic [4:0]  decoded_alu_op;
    logic [1:0]  operand_size;
    logic [1:0]  source_size;
    logic        mul_signed;
    logic        div_quotient_zf;
    flag_op_t    flag_op;
    logic        shift_is_double;
    logic        shift_right;
    logic [2:0]  shift_operation;
    logic        stack_op;
    logic        stack_dir;
    logic [2:0]  src_reg_sel;
    logic [2:0]  dst_reg_sel;
    logic [2:0]  seg_reg_sel;
    logic [7:0]  ea_base_onehot;
    logic [7:0]  ea_index_onehot;
    logic        ea_complex;
    logic        ea_uses_post_pop_esp;
    logic [3:0]  mem_seg;
    recipe_meta_t recipe;
    logic [2:0]  recipe_early;
} dtc_ent_t;
localparam integer DTC_W = 213;         // its bits
// synthesis translate_off
initial if ($bits(dtc_ent_t) != DTC_W) $fatal(1, "P2I DTC: an entry has %0d bits", $bits(dtc_ent_t));
// synthesis translate_on

logic       dtc_off_sim = 1'b0;
logic [3:0] dtc_break_sim = 4'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dtc_off")) dtc_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_dtc_break=%d", dtc_break_sim)) dtc_break_sim = 4'd0;
// synthesis translate_on

reg  [DTC_W-1:0] dtc_q;                 // the answer of the last read (the RAM's output)
dtc_ent_t        dtc_e;
assign dtc_e = dtc_q;
reg              dtc_rd_r;              // ...for a relative branch
// P2i Lab (dtc2): +p2i_dtc2_off (simulation): an entry that is written ends the one of the line's other half, one for each line as before;
// +p2i_dtc2_break (simulation only, a broken version for the checks): a line that comes in ends the lower half's entry alone.
logic            dtc2_off_sim = 1'b0, dtc2_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dtc2_off")) dtc2_off_sim = 1'b1;
initial if ($test$plusargs("p2i_dtc2_break")) dtc2_break_sim = 1'b1;
// synthesis translate_on
reg              dtc_v0_q, dtc_v1_q;    // the entries of the two halves of the line read count
wire             dtc_v = dtc_t[3] ? dtc_v1_q : dtc_v0_q;
assign dtc_sel  = dtc_v && ((dtc_e.t == dtc_t[2:0]) || (dtc_break_sim == 4'd2)) &&
                  ((dtc_e.d == D) || (dtc_break_sim == 4'd3)) && (dtc_e.pe == pe_next) &&
                  dtc_rd_r && dtc_ok && !dtc_off_sim;
// P2i Lab (dtcmode, timing only, 2026-12-23): the fetch unit's own copy (dtc_sel_f), with the mode from two registers: code32_r of this unit, two clocks behind
// CS.D, and pe_enable (decoder_native_pe_r, z486.sv), one behind CR0.PE and EFLAGS.VM. The mode came across the core, then this select, then the place of the
// flush's window (112 readers), the window and the decode ROM's address. The three bits change in the microcode of a far transfer, an interrupt, a MOV CR0 or
// LMSW only, and a flush follows in the same instruction: the next relative branch is in EX some clocks later. Checks "P2I DTCMODE" (simulation): here, the two
// selects are the same in every flush that reads them and in every other clock in which the registers are up to date; z486.sv: they are up to date in the flush
// of every such branch. +p2i_dtcmode_break=N (simulation only, broken versions for them): 1, the mode is not compared; 3, CS.D alone is not; 4, PE alone is
// not; 2, see z486.sv. Test: tests/p2i/p2i_dtcmode.
logic dtcmode_break_sim = 1'b0;
// synthesis translate_off
logic [2:0] p2i_dtm_b = 3'd0;
initial if (!$value$plusargs("p2i_dtcmode_break=%d", p2i_dtm_b)) p2i_dtm_b = 3'd0;
always @* dtcmode_break_sim = (p2i_dtm_b == 3'd1) || ((p2i_dtm_b == 3'd3) && (dtc_e.pe == pe_enable)) || ((p2i_dtm_b == 3'd4) && (dtc_e.d == code32_r));
// synthesis translate_on
assign dtc_sel_f = dtc_v && ((dtc_e.t == dtc_t[2:0]) || (dtc_break_sim == 4'd2)) &&
                   ((((dtc_e.d == code32_r) || (dtc_break_sim == 4'd3)) && (dtc_e.pe == pe_enable)) || dtcmode_break_sim) &&
                   dtc_rd_r && dtc_ok && !dtc_off_sim;
// P2i Lab (dtpar, timing only, 2026-12-24): dtc_sel_f stood two gates behind the RAM that keeps the instructions, and chose the place of the flush's
// window (flk_p in prefetch.sv, 112 readers) in a third one. It goes there in three kept parts now (registers and the RAM's answer, one gate
// each), and flk_p's own gate joins them. Check "P2I DTPAR" (simulation): the three together are dtc_sel_f in every clock. +p2i_dtpar_break=N
// (simulation only, broken versions for it): 1, bit 0 of the place is not compared; 2, the mode is not.
logic [1:0] dtpar_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_dtpar_break=%d", dtpar_break_sim)) dtpar_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [2:0] dtc_par;
assign dtc_par[0] = dtc_v && dtc_rd_r && dtc_ok && !dtc_off_sim;                                   // (dtc2: five inputs; the place, six)
assign dtc_par[1] = ((dtc_e.t[2:1] == dtc_t[2:1]) && ((dtc_e.t[0] == dtc_t[0]) || (dtpar_break_sim == 2'd1))) || (dtc_break_sim == 4'd2);
assign dtc_par[2] = (((dtc_e.d == code32_r) || (dtc_break_sim == 4'd3)) && (dtc_e.pe == pe_enable)) || dtcmode_break_sim || (dtpar_break_sim == 2'd2);
assign dtc_sel_p  = dtc_par;
// synthesis translate_off
longint p2i_dtp_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ((&dtc_par) !== dtc_sel_f)
        $fatal(1, "P2I DTPAR MISMATCH: the target's instruction is kept: parts %b, whole %b (its place %h, target %h)", dtc_par, dtc_sel_f, dtc_e.t, dtc_t[2:0]);
    if (q_flush && dtc_hit && (&dtc_par)) p2i_dtp_n[0] <= p2i_dtp_n[0] + 1;
    if (q_flush && dtc_hit && !(&dtc_par) && ((dtc_par[0] + dtc_par[1] + dtc_par[2]) == 2'd2)) p2i_dtp_n[1] <= p2i_dtp_n[1] + 1;
end
final $display("[decoder] dtpar coverage: flushes into a kept instruction %0d, into a line where one part alone says no %0d", p2i_dtp_n[0], p2i_dtp_n[1]);
longint p2i_dtm_n [0:2] = '{default: 0};
wire    p2i_dtm_f = q_flush && dtc_hit;                                         // a flush that reads the select
wire    p2i_dtm_s = {code32_r, pe_enable} === {D, pe_next};                     // the two registers are up to date
wire    p2i_dtm_o = dtc_v && (dtc_e.t == dtc_t[2:0]) && dtc_rd_r && dtc_ok && !dtc_off_sim &&
                    ((dtc_e.d != D) || (dtc_e.pe != pe_next));                  // the answer is one kept in another mode: only the mode says no
always @(posedge clk) if (reset_n) begin
    if ((p2i_dtm_f || p2i_dtm_s) && (dtc_sel_f !== dtc_sel))
        $fatal(1, "P2I DTCMODE MISMATCH: the target's instruction is kept %b, before %b (flush %b; its mode %b %b, now %b %b, the two registers %b %b)",
               dtc_sel_f, dtc_sel, p2i_dtm_f, dtc_e.d, dtc_e.pe, D, pe_next, code32_r, pe_enable);
    if (p2i_dtm_f && dtc_sel_f) p2i_dtm_n[0] <= p2i_dtm_n[0] + 1;
    if (p2i_dtm_f && p2i_dtm_o) p2i_dtm_n[1] <= p2i_dtm_n[1] + 1;
    if (p2i_dtm_s && p2i_dtm_o) p2i_dtm_n[2] <= p2i_dtm_n[2] + 1;
end
final $display("[decoder] dtcmode coverage: flushes into a kept instruction %0d, on one kept in another mode %0d; clocks with one kept in another mode as the answer %0d",
               p2i_dtm_n[0], p2i_dtm_n[1], p2i_dtm_n[2]);
// synthesis translate_on
assign dtc_end  = dtc_e.e;
assign dtx_x    = dtc_e.x;
assign dtc_take = q_flush && dtc_hit && dtc_sel;

// the instruction as D1 hands it off. What D2 and the units behind it do not read is 0 here.
function automatic decoder_work_t dtc_unpack(input dtc_ent_t x);
    decoder_work_t w;
    begin
        w = '0;
        w.lit1_kind = x.k1;
        w.lit2_kind = x.k2;
        w.lit1_size = x.s1;
        w.lit2_size = x.s2;
        w.lit1_sign_extend = x.x1;
        w.lit2_sign_extend = x.x2;
        w.lit1_mirror_disp = x.m1;
        w.fields_fit = x.fit;
        w.entry.opcode = x.opcode;
        w.entry.modrm = x.modrm;
        w.entry.sib = x.sib;
        w.entry.has_modrm = x.has_modrm;
        w.entry.has_sib = x.has_sib;
        w.entry.has_0f = x.has_0f;
        w.entry.has_rep = x.has_rep;
        w.entry.prefix_count = x.prefix_count;
        w.entry.entry_point = x.entry_point;
        w.entry.ucode_action = x.ucode_action;
        w.entry.boundary_action = x.boundary_action;
        w.entry.data32 = x.data32;
        w.entry.addr32 = x.addr32;
        w.entry.rep_lock = x.rep_lock;
        w.entry.seg = x.seg;
        w.entry.length = x.length;
        w.entry.has_moffs = x.has_moffs;
        w.entry.vipt_alu = x.vipt_alu;
        w.entry.vipt_cmpf = x.vipt_cmpf;
        w.entry.vipt_rev = x.vipt_rev;
        w.entry.vipt_imm = x.vipt_imm;
        w.entry.vipt_srcreg = x.vipt_srcreg;
        w.entry.vipt_st = x.vipt_st;
        w.entry.vipt_kcf = x.vipt_kcf;
        w.entry.sh1w = x.sh1w;
        w.entry.shl1 = x.shl1;
        w.entry.cmptest_is_cmp = x.cmptest_is_cmp;
        w.entry.port_io = x.port_io;
        w.entry.ind_is_ea = x.ind_is_ea;
        w.entry.rel_branch_kind = REL_BRANCH_NONE;
        w.entry.branch_condition = x.branch_condition;
        w.entry.repeat_kind = x.repeat_kind;
        w.entry.decoded_alu_op = x.decoded_alu_op;
        w.entry.operand_size = x.operand_size;
        w.entry.source_size = x.source_size;
        w.entry.mul_signed = x.mul_signed;
        w.entry.div_quotient_zf = x.div_quotient_zf;
        w.entry.flag_op = x.flag_op;
        if (!x.has_0f && (x.opcode[7:3] == 5'b11011))
            w.entry.fop = {x.opcode[2:0], x.modrm};
        w.entry.shift_is_double = x.shift_is_double;
        w.entry.shift_right = x.shift_right;
        w.entry.shift_operation = x.shift_operation;
        w.entry.stack_op = x.stack_op;
        w.entry.stack_dir = x.stack_dir;
        w.entry.src_reg_sel = x.src_reg_sel;
        w.entry.dst_reg_sel = x.dst_reg_sel;
        w.entry.seg_reg_sel = x.seg_reg_sel;
        w.entry.ea_base_onehot = x.ea_base_onehot;
        w.entry.ea_index_onehot = x.ea_index_onehot;
        w.entry.ea_complex = x.ea_complex;
        w.entry.ea_uses_post_pop_esp = x.ea_uses_post_pop_esp;
        w.entry.mem_seg = x.mem_seg;
        w.entry.recipe = x.recipe;
        w.entry.recipe_early = x.recipe_early;
        dtc_unpack = w;
    end
endfunction
decoder_work_t dtc_work;
assign dtc_work = dtc_unpack(dtc_e);
assign dtc_entry = dtc_work.entry;
`endif

// P2i Lab (earraw, timing only, both cores, 2026-12-22): the numbers of the address registers go from D1's window to the address unit's
// registers, far away. The opcode's table came first on that way (has_modrm: three levels, 67 loads), then the ModR/M byte that it clears,
// then the registers it names: twelve levels in all. Both now start from the window side by side: the registers as the ModR/M and SIB
// bytes name them, and whether there is such a byte; address_unit.sv puts them together in its last gate. Check "P2I EAIDX" there,
// against the entry's own selects. +p2i_earraw_break=N (simulation only, broken versions for it): 1, every opcode has a ModR/M byte;
// 2, LOOP's count register is not named.
logic [1:0] earraw_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_earraw_break=%d", earraw_break_sim)) earraw_break_sim = 2'd0;
// synthesis translate_on
wire        ear_sib = addr32 && (modrm[7:6] != 2'b11) && (modrm[2:0] == 3'b100);
wire [15:0] ear_r16 = decode_base_register_16(modrm);
always_comb begin
    d1_ea_raw           = '0;
    d1_ea_raw.base_sel  = addr32 ? decode_base_register_32(modrm, sib_b, ear_sib) : ear_r16[7:0];
    d1_ea_raw.index_sel = addr32 ? decode_index_register_32(sib_b, ear_sib) : ear_r16[15:8];
    d1_ea_raw.scale     = ear_sib ? sib_b[7:6] : 2'b00;
    d1_ea_raw.s2b       = ear_sib && (sib_b[5:3] == 3'b100);
    d1_ea_raw.is16      = !addr32;
end
`Z486_KEEP_NODE wire ear_on = lg_p[0] || (lg_n[34] && lg_n[35] && (hasmod_break_sim != 2'd2)) || (earraw_break_sim == 2'd1);            // (hasmod: has_modrm)
// synthesis translate_off
wire [11:0] p2i_hm_ctl = pla_control_opcode_lookup(prefix_0f, opcode);
wire        p2i_hm_ref = p2i_hm_ctl[2] & ~p2i_hm_ctl[0];
longint     p2i_hm_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ((prefix_0f || !is_prefix(opcode)) && ({d1_hm, ear_on} !== {p2i_hm_ref, p2i_hm_ref || (earraw_break_sim == 2'd1)}))
        $fatal(1, "P2I HASMOD MISMATCH: opcode %02x (0F %b) has a ModR/M byte %b, for the address %b, by the table %b", opcode, prefix_0f, d1_hm, ear_on, p2i_hm_ref);
    if (d1_handoff && !q_flush) p2i_hm_n[lg_p[0] ? 1 : d1_hm ? 2 : 0] <= p2i_hm_n[lg_p[0] ? 1 : d1_hm ? 2 : 0] + 1;
end
final $display("[decoder] hasmod coverage: opcodes without a ModR/M byte %0d, with one %0d, MOV CRn, DRn, TRn %0d", p2i_hm_n[0], p2i_hm_n[1], p2i_hm_n[2]);
// synthesis translate_on
assign d1_ea_on = ear_on;
assign d1_ea_si = !prefix_0f && (opcode[7:1] == 7'b1010110);                                                     // P2i Lab (lods3)
`ifdef P2I_CORE_FAST
assign d1_ea_cx = !prefix_0f && (opcode[7:1] == 7'b1110001) && (data32 == addr32) &&                      // (instr_loop1)
                  (prefix_rep_lock == PREFIX_NOREPLOCK) && !prefix_lock && !fast_off && !loop1_off_sim && (earraw_break_sim != 2'd2);
`else
assign d1_ea_cx = 1'b0;
`endif

always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        code32_r <= 1'b0;
        skel_v <= 1'b0;
        prefix_66 <= 1'b0;
        prefix_67 <= 1'b0;
        prefix_0f <= 1'b0;
        prefix_rep <= 1'b0;
        prefix_count <= 4'd0;
        prefix_rep_lock <= PREFIX_NOREPLOCK;
        prefix_lock <= 1'b0;
        prefix_seg <= PREFIX_NOSEG;
        pfh_d0_r <= 1'b0;
        pfh_d6_r <= 1'b0;
    end else if (q_flush) begin
        code32_r <= D;
`ifdef P2I_CORE_FAST
        skel_v <= dtc_take;                     // P2i Lab (dtc): D2 takes the target's instruction, when it is kept (skelen: the registers below)
`else
        skel_v <= 1'b0;
`endif
        prefix_66 <= 1'b0;
        prefix_67 <= 1'b0;
        prefix_0f <= 1'b0;
        prefix_rep <= 1'b0;
        prefix_count <= 4'd0;
        prefix_rep_lock <= PREFIX_NOREPLOCK;
        prefix_lock <= 1'b0;
        prefix_seg <= PREFIX_NOSEG;
    end else begin
        code32_r <= D;
        if (consume_prefix || consume_0f) begin
            if (consume_0f) begin
                prefix_0f <= 1'b1;
            end else begin
                prefix_count <= prefix_count + 4'd1;
                if ((prefix_count == 4'd14) && !len15_off_sim && (len15_break_sim != 2'd2)) prefix_0f <= 1'b1;      // (len15)
                unique case (opcode)
                    8'h66: prefix_66 <= 1'b1;
                    8'h67: prefix_67 <= 1'b1;
                    8'hf0: begin
                        prefix_rep_lock <= PREFIX_LOCK;
                        prefix_lock <= 1'b1;
                    end
                    8'hf2: begin
                        prefix_rep_lock <= PREFIX_REPNE;
                        prefix_rep <= 1'b1;
                    end
                    8'hf3: begin
                        prefix_rep_lock <= PREFIX_REP;
                        prefix_rep <= 1'b1;
                    end
                    8'h26, 8'h2e, 8'h36, 8'h3e, 8'h64, 8'h65:
                        prefix_seg <= prefix_seg_code(opcode);
                    default: ;
                endcase
            end
            if ((prefix_count == 4'd14) && !len15_off_sim && (len15_break_sim != 2'd3)) prefix_67 <= code32_r;            // (len15: no SIB byte)
        end

        if (d1_handoff) begin
            // The skeleton carries the prefix state; clear for the next one.
            prefix_66 <= 1'b0;
            prefix_67 <= 1'b0;
            prefix_0f <= 1'b0;
            prefix_rep <= 1'b0;
            prefix_count <= 4'd0;
            prefix_rep_lock <= PREFIX_NOREPLOCK;
            prefix_lock <= 1'b0;
            prefix_seg <= PREFIX_NOSEG;
        end
        // P2i Lab (pfxh): what the byte taken too makes of it; and given back, when it was another one (D1 stands still then)
        pfh_d0_r <= k1q_pfh && !k1q_pfh66 && (d1_handoff || (consume_prefix && !prefix_count[3]));
        pfh_d6_r <= k1q_pfh && k1q_pfh66 && d1_handoff;
        if (k1q_pfh && !k1q_pfh66 && (d1_handoff || (consume_prefix && !prefix_count[3])))
            prefix_0f <= 1'b1;
        if (k1q_pfh && k1q_pfh66 && d1_handoff) begin
            prefix_66 <= 1'b1;
            if (pfxh_break_sim != 3'd4) prefix_count <= 4'd1;
        end
        if (k1q_pfu && (pfxh_break_sim != 3'd3)) begin
            if (pfh_d0_r)
                prefix_0f <= 1'b0;
            if (pfh_d6_r) begin
                prefix_66 <= 1'b0;
                prefix_count <= 4'd0;
            end
        end

        // D2 takes D1's instruction when it is empty or its instruction issues.
        if (d1_handoff) begin
`ifndef P2I_CORE_FAST
            skel <= handoff_d2;
            skel_cls <= issue_class(handoff_d2.entry);     // (d2pre)
            skel_lit_off <= handoff_lit_off;
`endif
            skel_v <= 1'b1;
        end else if (i_issue) begin
            skel_v <= 1'b0;
        end
    end
end

`ifdef P2I_CORE_FAST
// P2i Lab (skelen, timing only, 2026-12-23): THE REGISTERS OF D2 by groups, each with its own load line and its own select (z486.sv: one gate
// behind the late signals). A field belongs to the group in whose neighbourhood it is read. No reset: skel_v tells whether they count.
// Check "P2I SKELEN" (below): the former statements in every clock.
iss_class_t skl_ck, skl_ch;
assign skl_ck = issue_class(dtc_work.entry);
assign skl_ch = issue_class(handoff_d2.entry);
always_ff @(posedge clk) begin
    if (skl_en[0]) begin                                                             // the segment, the kind of address
        skel.entry.addr32 <= skl_q[0] ? dtc_work.entry.addr32 : handoff_d2.entry.addr32;
        skel.entry.seg <= skl_q[0] ? dtc_work.entry.seg : handoff_d2.entry.seg;
        skel.entry.has_moffs <= skl_q[0] ? dtc_work.entry.has_moffs : handoff_d2.entry.has_moffs;
        skel.entry.ind_is_ea <= skl_q[0] ? dtc_work.entry.ind_is_ea : handoff_d2.entry.ind_is_ea;
        skel.entry.stack_op <= skl_q[0] ? dtc_work.entry.stack_op : handoff_d2.entry.stack_op;
        skel.entry.stack_dir <= skl_q[0] ? dtc_work.entry.stack_dir : handoff_d2.entry.stack_dir;
        skel.entry.mem_seg <= skl_q[0] ? dtc_work.entry.mem_seg : handoff_d2.entry.mem_seg;
        skel.entry.recipe.uses_ea <= skl_q[0] ? dtc_work.entry.recipe.uses_ea : handoff_d2.entry.recipe.uses_ea;
    end
    if (skl_en[1]) begin                                                             // the opcode and the operands
        skel.entry.opcode <= skl_q[1] ? dtc_work.entry.opcode : handoff_d2.entry.opcode;
        skel.entry.modrm <= skl_q[1] ? dtc_work.entry.modrm : handoff_d2.entry.modrm;
        skel.entry.has_0f <= skl_q[1] ? dtc_work.entry.has_0f : handoff_d2.entry.has_0f;
        skel.entry.has_rep <= skl_q[1] ? dtc_work.entry.has_rep : handoff_d2.entry.has_rep;
        skel.entry.data32 <= skl_q[1] ? dtc_work.entry.data32 : handoff_d2.entry.data32;
        skel.entry.has_d_bit <= skl_q[1] ? dtc_work.entry.has_d_bit : handoff_d2.entry.has_d_bit;
        skel.entry.has_embedded_register <= skl_q[1] ? dtc_work.entry.has_embedded_register : handoff_d2.entry.has_embedded_register;
        skel.entry.has_w_bit <= skl_q[1] ? dtc_work.entry.has_w_bit : handoff_d2.entry.has_w_bit;
        skel.entry.is_pushpop_seg <= skl_q[1] ? dtc_work.entry.is_pushpop_seg : handoff_d2.entry.is_pushpop_seg;
        skel.entry.update_flags <= skl_q[1] ? dtc_work.entry.update_flags : handoff_d2.entry.update_flags;
        skel.entry.vipt_alu <= skl_q[1] ? dtc_work.entry.vipt_alu : handoff_d2.entry.vipt_alu;
        skel.entry.vipt_cmpf <= skl_q[1] ? dtc_work.entry.vipt_cmpf : handoff_d2.entry.vipt_cmpf;
        skel.entry.vipt_rev <= skl_q[1] ? dtc_work.entry.vipt_rev : handoff_d2.entry.vipt_rev;
        skel.entry.vipt_imm <= skl_q[1] ? dtc_work.entry.vipt_imm : handoff_d2.entry.vipt_imm;
        skel.entry.vipt_srcreg <= skl_q[1] ? dtc_work.entry.vipt_srcreg : handoff_d2.entry.vipt_srcreg;
        skel.entry.vipt_st <= skl_q[1] ? dtc_work.entry.vipt_st : handoff_d2.entry.vipt_st;
        skel.entry.vipt_kcf <= skl_q[1] ? dtc_work.entry.vipt_kcf : handoff_d2.entry.vipt_kcf;
        skel.entry.sh1w <= skl_q[1] ? dtc_work.entry.sh1w : handoff_d2.entry.sh1w;
        skel.entry.shl1 <= skl_q[1] ? dtc_work.entry.shl1 : handoff_d2.entry.shl1;
        skel.entry.cmptest_is_cmp <= skl_q[1] ? dtc_work.entry.cmptest_is_cmp : handoff_d2.entry.cmptest_is_cmp;
        skel.entry.branch_condition <= skl_q[1] ? dtc_work.entry.branch_condition : handoff_d2.entry.branch_condition;
        skel.entry.decoded_alu_op <= skl_q[1] ? dtc_work.entry.decoded_alu_op : handoff_d2.entry.decoded_alu_op;
        skel.entry.operand_size <= skl_q[1] ? dtc_work.entry.operand_size : handoff_d2.entry.operand_size;
        skel.entry.source_size <= skl_q[1] ? dtc_work.entry.source_size : handoff_d2.entry.source_size;
        skel.entry.mul_signed <= skl_q[1] ? dtc_work.entry.mul_signed : handoff_d2.entry.mul_signed;
        skel.entry.div_quotient_zf <= skl_q[1] ? dtc_work.entry.div_quotient_zf : handoff_d2.entry.div_quotient_zf;
        skel.entry.shift_is_double <= skl_q[1] ? dtc_work.entry.shift_is_double : handoff_d2.entry.shift_is_double;
        skel.entry.shift_right <= skl_q[1] ? dtc_work.entry.shift_right : handoff_d2.entry.shift_right;
        skel.entry.shift_operation <= skl_q[1] ? dtc_work.entry.shift_operation : handoff_d2.entry.shift_operation;
        skel.entry.src_reg_sel <= skl_q[1] ? dtc_work.entry.src_reg_sel : handoff_d2.entry.src_reg_sel;
        skel.entry.dst_reg_sel <= skl_q[1] ? dtc_work.entry.dst_reg_sel : handoff_d2.entry.dst_reg_sel;
        skel.entry.seg_reg_sel <= skl_q[1] ? dtc_work.entry.seg_reg_sel : handoff_d2.entry.seg_reg_sel;
    end
    if (skl_en[2]) begin                                                             // the recipe, the microcode entry, the address registers
        skel.entry.sib <= skl_q[2] ? dtc_work.entry.sib : handoff_d2.entry.sib;
        skel.entry.has_sib <= skl_q[2] ? dtc_work.entry.has_sib : handoff_d2.entry.has_sib;
        skel.entry.entry_point <= skl_q[2] ? dtc_work.entry.entry_point : handoff_d2.entry.entry_point;
        skel.entry.ucode_action <= skl_q[2] ? dtc_work.entry.ucode_action : handoff_d2.entry.ucode_action;
        skel.entry.boundary_action <= skl_q[2] ? dtc_work.entry.boundary_action : handoff_d2.entry.boundary_action;
        skel.entry.rep_lock <= skl_q[2] ? dtc_work.entry.rep_lock : handoff_d2.entry.rep_lock;
        skel.entry.repeat_kind <= skl_q[2] ? dtc_work.entry.repeat_kind : handoff_d2.entry.repeat_kind;
        skel.entry.flag_op <= skl_q[2] ? dtc_work.entry.flag_op : handoff_d2.entry.flag_op;
        skel.entry.fop <= skl_q[2] ? dtc_work.entry.fop : handoff_d2.entry.fop;
        skel.entry.ea_base_onehot <= skl_q[2] ? dtc_work.entry.ea_base_onehot : handoff_d2.entry.ea_base_onehot;
        skel.entry.ea_index_onehot <= skl_q[2] ? dtc_work.entry.ea_index_onehot : handoff_d2.entry.ea_index_onehot;
        skel.entry.recipe_gpr_read_mask <= skl_q[2] ? dtc_work.entry.recipe_gpr_read_mask : handoff_d2.entry.recipe_gpr_read_mask;
        skel.entry.recipe_early <= skl_q[2] ? dtc_work.entry.recipe_early : handoff_d2.entry.recipe_early;
        skel.entry.recipe.hardwired <= skl_q[2] ? dtc_work.entry.recipe.hardwired : handoff_d2.entry.recipe.hardwired;
        skel.entry.recipe.multi_ustep <= skl_q[2] ? dtc_work.entry.recipe.multi_ustep : handoff_d2.entry.recipe.multi_ustep;
        skel.entry.recipe.commit_sel <= skl_q[2] ? dtc_work.entry.recipe.commit_sel : handoff_d2.entry.recipe.commit_sel;
        skel.entry.recipe.slot_has_work <= skl_q[2] ? dtc_work.entry.recipe.slot_has_work : handoff_d2.entry.recipe.slot_has_work;
        skel.entry.recipe.reads_flags <= skl_q[2] ? dtc_work.entry.recipe.reads_flags : handoff_d2.entry.recipe.reads_flags;
        skel.entry.recipe.reads_dst <= skl_q[2] ? dtc_work.entry.recipe.reads_dst : handoff_d2.entry.recipe.reads_dst;
        skel.entry.recipe.reads_src <= skl_q[2] ? dtc_work.entry.recipe.reads_src : handoff_d2.entry.recipe.reads_src;
        skel.entry.recipe.reads_ecx <= skl_q[2] ? dtc_work.entry.recipe.reads_ecx : handoff_d2.entry.recipe.reads_ecx;
        skel.entry.recipe.writes_srcreg <= skl_q[2] ? dtc_work.entry.recipe.writes_srcreg : handoff_d2.entry.recipe.writes_srcreg;
        skel.entry.recipe.op_byte <= skl_q[2] ? dtc_work.entry.recipe.op_byte : handoff_d2.entry.recipe.op_byte;
        skel.entry.recipe.jcc <= skl_q[2] ? dtc_work.entry.recipe.jcc : handoff_d2.entry.recipe.jcc;
        skel.entry.recipe.writes_flags <= skl_q[2] ? dtc_work.entry.recipe.writes_flags : handoff_d2.entry.recipe.writes_flags;
        skel.entry.recipe.br_rel <= skl_q[2] ? dtc_work.entry.recipe.br_rel : handoff_d2.entry.recipe.br_rel;
    end
    if (skl_en[3]) begin                                                             // lengths and the literals' plan
        skel.entry.has_modrm <= skl_q[3] ? dtc_work.entry.has_modrm : handoff_d2.entry.has_modrm;
        if (!skelen_break) skel.entry.prefix_count <= skl_q[3] ? dtc_work.entry.prefix_count : handoff_d2.entry.prefix_count;
        skel.entry.immediate <= skl_q[3] ? dtc_work.entry.immediate : handoff_d2.entry.immediate;
        skel.entry.displacement <= skl_q[3] ? dtc_work.entry.displacement : handoff_d2.entry.displacement;
        skel.entry.imm_size <= skl_q[3] ? dtc_work.entry.imm_size : handoff_d2.entry.imm_size;
        skel.entry.length <= skl_q[3] ? dtc_work.entry.length : handoff_d2.entry.length;
        skel.entry.loop1 <= skl_q[3] ? dtc_work.entry.loop1 : handoff_d2.entry.loop1;
        skel.entry.port_io <= skl_q[3] ? dtc_work.entry.port_io : handoff_d2.entry.port_io;
        skel.entry.rel_branch_kind <= skl_q[3] ? dtc_work.entry.rel_branch_kind : handoff_d2.entry.rel_branch_kind;
        skel.entry.branch_rel8 <= skl_q[3] ? dtc_work.entry.branch_rel8 : handoff_d2.entry.branch_rel8;
        skel.entry.ea_complex <= skl_q[3] ? dtc_work.entry.ea_complex : handoff_d2.entry.ea_complex;
        skel.entry.ea_uses_post_pop_esp <= skl_q[3] ? dtc_work.entry.ea_uses_post_pop_esp : handoff_d2.entry.ea_uses_post_pop_esp;
        skel.lit1_kind <= skl_q[3] ? dtc_work.lit1_kind : handoff_d2.lit1_kind;
        skel.lit2_kind <= skl_q[3] ? dtc_work.lit2_kind : handoff_d2.lit2_kind;
        skel.lit1_size <= skl_q[3] ? dtc_work.lit1_size : handoff_d2.lit1_size;
        skel.lit2_size <= skl_q[3] ? dtc_work.lit2_size : handoff_d2.lit2_size;
        skel.lit1_sign_extend <= skl_q[3] ? dtc_work.lit1_sign_extend : handoff_d2.lit1_sign_extend;
        skel.lit2_sign_extend <= skl_q[3] ? dtc_work.lit2_sign_extend : handoff_d2.lit2_sign_extend;
        skel.lit1_mirror_disp <= skl_q[3] ? dtc_work.lit1_mirror_disp : handoff_d2.lit1_mirror_disp;
        skel.lit2_mirror_disp <= skl_q[3] ? dtc_work.lit2_mirror_disp : handoff_d2.lit2_mirror_disp;
        skel.fields_fit <= skl_q[3] ? dtc_work.fields_fit : handoff_d2.fields_fit;
        skel.need_sib <= skl_q[3] ? dtc_work.need_sib : handoff_d2.need_sib;
        skel.body_len <= skl_q[3] ? dtc_work.body_len : handoff_d2.body_len;
        skel.adv_len <= skl_q[3] ? dtc_work.adv_len : handoff_d2.adv_len;
        skel.pending_imm_size <= skl_q[3] ? dtc_work.pending_imm_size : handoff_d2.pending_imm_size;
        skel.pending_imm_sign_extend <= skl_q[3] ? dtc_work.pending_imm_sign_extend : handoff_d2.pending_imm_sign_extend;
        skel_lit_off <= skl_q[3] ? dtc_e.lit_off : handoff_lit_off;
    end
    if (skl_en[0] && !(skl_q[0] && (d2pre_break_sim == 2'd1))) begin                    // (d2pre) a moffs address
        skel_cls.x0_moffs <= skl_q[0] ? skl_ck.x0_moffs : skl_ch.x0_moffs;
    end
    if (skl_en[2] && !(skl_q[2] && (d2pre_break_sim == 2'd1))) begin                    // (d2pre) the class
        skel_cls.x0_mem <= skl_q[2] ? skl_ck.x0_mem : skl_ch.x0_mem;
        skel_cls.x0_stk32 <= skl_q[2] ? skl_ck.x0_stk32 : skl_ch.x0_stk32;
        skel_cls.y0_stk <= skl_q[2] ? skl_ck.y0_stk : skl_ch.y0_stk;
        skel_cls.rmw <= skl_q[2] ? skl_ck.rmw : skl_ch.rmw;
        skel_cls.slot_none <= skl_q[2] ? skl_ck.slot_none : skl_ch.slot_none;
        skel_cls.slot_sbbs <= skl_q[2] ? skl_ck.slot_sbbs : skl_ch.slot_sbbs;
        skel_cls.slot_wr <= skl_q[2] ? skl_ck.slot_wr : skl_ch.slot_wr;
        skel_cls.early_load <= skl_q[2] ? skl_ck.early_load : skl_ch.early_load;
        skel_cls.x87m <= skl_q[2] ? skl_ck.x87m : skl_ch.x87m;
        skel_cls.st <= skl_q[2] ? skl_ck.st : skl_ch.st;                                          // P2i Lab (rmw1)
        skel_cls.st_ok <= skl_q[2] ? skl_ck.st_ok : skl_ch.st_ok;
        skel_cls.ea_rd <= skl_q[2] ? skl_ck.ea_rd : skl_ch.ea_rd;
    end
end
`endif

//=============================================================================
// D2 - literal capture + entry resolution
//=============================================================================

// Phase A = fields as handed off; phase B = field A captured (workB holds
// the merged entry), literal window advanced by lit1_size.
reg            d2_phaseB;
// synthesis translate_off
decoder_work_t workB;                       // P2i Lab (lits, below): the former form, for its check
// synthesis translate_on

wire [2:0] sizeA    = skel.lit1_size;
wire [2:0] sizeB    = skel.lit2_size;
wire       has_litA = (skel.lit1_kind != LIT_NONE);
wire       has_litB = (skel.lit2_kind != LIT_NONE);
wire [3:0] sizeAB   = {1'b0, sizeA} + {1'b0, sizeB};

// Once field A is in the registered window, the live literal port is free to
// preread field B while D2 interprets A.
wire d2_window_valid = skel_window_valid_r;
wire prefetch_fieldB = skel_v && d2_window_valid && !d2_phaseB &&
                       has_litB && !skel.fields_fit;
wire [4:0] resident_lit_off = skel_lit_off +
                              ((d2_phaseB || prefetch_fieldB)
                                  ? {2'b00, sizeA} : 5'd0);
assign k2p_off = resident_lit_off;
assign k2p_lit = skel_lit_off;                                                              // P2i Lab (k2sel, prefetch.sv)
assign k2p_sz  = sizeA;
`Z486_KEEP_NODE wire k2two = d2_phaseB || prefetch_fieldB;
assign k2p_two = k2two;

// D1 carries raw bytes, not parsed literals. D2 selects the literal start from
// the registered window; the second field uses the live literal port only when
// both fields do not fit in this 32-bit view.
wire [31:0] skel_raw_lit_win =
    skel_raw_lit_off_r == 2'd0 ? skel_lit_r :
    skel_raw_lit_off_r == 2'd1 ? {skel_raw_hi_r[7:0],  skel_lit_r[31:8]}  :
    skel_raw_lit_off_r == 2'd2 ? {skel_raw_hi_r[15:0], skel_lit_r[31:16]} :
                                 {skel_raw_hi_r[23:0], skel_lit_r[31:24]};
wire [31:0] skel_lit_win = skel_window_raw_r ? skel_raw_lit_win : skel_lit_r;
// P2i Lab (mofflit, timing only, 2026-12-17): a MOV between the accumulator and a moffs address has that address as its only
// literal, the first one: the address adder takes it here instead of behind the selection of the entry's immediate.
// Check "P2I MOFFLIT" in address_unit.sv. +p2i_mofflit_break=1 (simulation only): the window is not moved to the literal.
logic       mofflit_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_mofflit_break")) mofflit_break_sim = 1'b1;
// synthesis translate_on
assign      moffs_lit = mofflit_break_sim ? skel_lit_r : skel_lit_win;
wire [31:0] winB = (sizeA == 3'd1) ? { 8'h00, skel_lit_win[31:8]}  :
                   (sizeA == 3'd2) ? {16'h0,  skel_lit_win[31:16]} :
                   (sizeA == 3'd3) ? {24'h0,  skel_lit_win[31:24]} : 32'h0;
// P2i Lab (lits, space only, 2026-12-23): THE LITERALS OF THE INSTRUCTION IN D2. Three readers of the window stood here, each with a whole entry
// behind it. Two are enough: the literal at the window's start (the first one, or in phase B the second) and the second behind the first.
// An immediate is one of them, the first one kept over phase B, or what D1 put there (MOV CRn's ModR/M byte). A displacement is asked of the
// entry only without a ModR/M byte (a branch, ENTER, a far pointer: address_unit.sv takes skel_disp_r): it is the first literal, whose low
// bytes the second one replaces, if there is one. Check "P2I LITS" (simulation), in every clock with an instruction in D2, against the former
// form, kept there. +p2i_lits_break=N (simulation only, broken versions for it): 1, the second one is not extended; 2, a far pointer's
// selector does not replace the offset's low bytes; 3, phase B loses the first immediate.
logic [1:0] lits_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_lits_break=%d", lits_break_sim)) lits_break_sim = 2'd0;
// synthesis translate_on
reg  [31:0] lts_kept_r;                     // phase B: the first literal
wire [31:0] lts_v1 = literal_value(skel_lit_win, d2_phaseB ? skel.lit2_size : skel.lit1_size,
                                   d2_phaseB ? skel.lit2_sign_extend : skel.lit1_sign_extend);
wire [31:0] lts_v2 = literal_value(winB, skel.lit2_size, skel.lit2_sign_extend && (lits_break_sim != 2'd1));
wire        lts_2  = d2_phaseB || skel.fields_fit;                                      // the second literal can be read
wire        lts_i1 = (d2_phaseB ? skel.lit2_kind : skel.lit1_kind) == LIT_IMM;
wire        lts_i2 = !d2_phaseB && skel.fields_fit && (skel.lit2_kind == LIT_IMM);
wire        lts_ik = !lts_i1 && !lts_i2 && d2_phaseB && (lits_break_sim != 2'd3);
wire        lts_i0 = !lts_i1 && !lts_i2 && !d2_phaseB;
wire [31:0] lts_imm = ({32{lts_i1}} & lts_v1) | ({32{lts_i2}} & lts_v2) | ({32{lts_ik}} & lts_kept_r) | ({32{lts_i0}} & skel.entry.immediate);
wire        lts_d0 = lts_2 && (skel.lit2_kind == LIT_DISP) && (lits_break_sim != 2'd2);  // the displacement's first byte is the second literal's
wire        lts_d1 = lts_d0 && skel.lit2_size[1];                                       //   and its second one (a selector)
wire [31:0] lts_dk = d2_phaseB ? lts_kept_r : lts_v1;
wire [15:0] lts_dn = d2_phaseB ? lts_v1[15:0] : lts_v2[15:0];
wire [31:0] lts_disp = {lts_dk[31:16], lts_d1 ? lts_dn[15:8] : lts_dk[15:8], lts_d0 ? lts_dn[7:0] : lts_dk[7:0]};
// synthesis translate_off
decoder_work_t capA;
decoder_work_t capAB;
decoder_work_t capB;
always_comb begin
    capA  = capture_literal(skel, skel_lit_win,
                            skel.lit1_kind, skel.lit1_size,
                            skel.lit1_sign_extend, skel.lit1_mirror_disp);
    capAB = capture_literal(capA, winB, capA.lit2_kind, capA.lit2_size,
                            capA.lit2_sign_extend, capA.lit2_mirror_disp);
    capB  = capture_literal(workB, skel_lit_win,
                            workB.lit2_kind, workB.lit2_size,
                            workB.lit2_sign_extend, workB.lit2_mirror_disp);
end
// synthesis translate_on

wire       finishing = d2_phaseB || skel.fields_fit;
wire [3:0] need_now  = d2_phaseB ? {1'b0, sizeB} :
                       !has_litA ? 4'd0 :
                       skel.fields_fit ? sizeAB : {1'b0, sizeA};
wire       bytes_ok  = (k2q_avail >= {2'b00, need_now}) || (skel.entry.length[4] && !len15_off_sim && (len15_break_sim != 2'd3));   // (len15)
wire       d2_can    = skel_v && d2_window_valid;
wire       d2_complete = d2_can && finishing;
assign     d2_done   = i_issue;
// Field A may capture while the output side is full (no push happens here).
wire       d2_stepA  = d2_can && !finishing;
wire       d2_late_capture = skel_v && !d2_window_valid && bytes_ok;

// A retained prefetch fault becomes architectural only when one of the decode
// stages is genuinely blocked on bytes, not while D1 is merely waiting for
// D2 to take its instruction.
wire d1_bytes_blocked = !skel_v && !consume_prefix && !consume_0f && !k1q_blk &&
                        !d1_struct_ready;
wire d2_bytes_blocked = skel_v && !d2_window_valid && !bytes_ok;
assign fetch_blocked = d1_bytes_blocked || d2_bytes_blocked;

// synthesis translate_off
decoder_work_t d2_final;                    // (lits: the former form)
always_comb begin
    d2_final = d2_phaseB ? capB :
               !has_litA ? skel :
               !has_litB ? capA :
               skel.fields_fit ? capAB : capA;
end
longint p2i_lts_n[5];
initial for (int k = 0; k < 5; k++) p2i_lts_n[k] = 0;
always @(posedge clk) begin
    if (d2_stepA) workB <= capA;
    if (reset_n && skel_v) begin
        if ((lts_imm !== d2_final.entry.immediate) || (!skel.entry.has_modrm && (lts_disp !== d2_final.entry.displacement)))
            $fatal(1, "P2I LITS MISMATCH: immediate %08x, before %08x, displacement %08x, before %08x (0f %b op %02x modrm %b %02x, literals %0d:%0d %0d:%0d, phase B %b, fit %b)",
                   lts_imm, d2_final.entry.immediate, lts_disp, d2_final.entry.displacement, skel.entry.has_0f, skel.entry.opcode, skel.entry.has_modrm,
                   skel.entry.modrm, skel.lit1_kind, skel.lit1_size, skel.lit2_kind, skel.lit2_size, d2_phaseB, skel.fields_fit);
        if (i_issue && has_litA) p2i_lts_n[0] <= p2i_lts_n[0] + 1;
        if (i_issue && lts_i2) p2i_lts_n[1] <= p2i_lts_n[1] + 1;
        if (i_issue && d2_phaseB) p2i_lts_n[2] <= p2i_lts_n[2] + 1;
        if (i_issue && lts_d0 && !d2_phaseB) p2i_lts_n[3] <= p2i_lts_n[3] + 1;
        if (i_issue && lts_d0 && d2_phaseB) p2i_lts_n[4] <= p2i_lts_n[4] + 1;
    end
end
final $display("[decoder] lits coverage: issues with a literal %0d, a second immediate beside the first literal %0d, phase B %0d, ENTER or a 16-bit far pointer %0d, a 32-bit one %0d",
               p2i_lts_n[0], p2i_lts_n[1], p2i_lts_n[2], p2i_lts_n[3], p2i_lts_n[4]);
// synthesis translate_on

always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        d2_phaseB <= 1'b0;
    end else if (q_flush) begin
        d2_phaseB <= 1'b0;
    end else if (incoming_capture) begin
        d2_phaseB <= 1'b0;
    end else if (d2_done) begin
        d2_phaseB <= 1'b0;
    end else if (d2_stepA) begin
        d2_phaseB <= 1'b1;
    end
end
always_ff @(posedge clk) if (d2_stepA) lts_kept_r <= lts_imm;                           // (lits; used in phase B only)

`ifdef P2I_CORE_FAST
// P2i Lab (skelen): the window's two halves by the lines of their group. The literal port's bytes are taken while D2 keeps its instruction (the
// second literal's clock, or a window that waited for its bytes): never in the clock of a hand-off. The upper half counts only behind one.
wire skl_late = d2_stepA || d2_late_capture;
always_ff @(posedge clk) begin
    if (skl_el[0]) skel_lit_r <= skl_q[4] ? dtc_e.lit : skl_late ? k2q : k1q[31:0];               // (litlast: skl_en[4] || skl_late)
    if (skl_en[4]) begin
        skel_raw_hi_r <= k1q[63:32];
        skel_raw_lit_off_r <= handoff_raw_lit_off;
    end
end
`endif
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
`ifndef P2I_CORE_FAST
        skel_raw_hi_r <= 32'h0;
        skel_raw_lit_off_r <= 2'd0;
        skel_lit_r <= 32'h0;
`endif
        skel_window_valid_r <= 1'b0;
        skel_window_raw_r <= 1'b0;
    end else if (q_flush) begin
`ifdef P2I_CORE_FAST
        skel_window_valid_r <= dtc_take;        // P2i Lab (dtc)
        skel_window_raw_r <= 1'b0;
`else
        skel_window_valid_r <= 1'b0;
`endif
    end else if (d1_handoff) begin
`ifndef P2I_CORE_FAST
        skel_lit_r <= k1q[31:0];
        skel_raw_hi_r <= k1q[63:32];
        skel_raw_lit_off_r <= handoff_raw_lit_off;
`endif
        skel_window_valid_r <= handoff_raw_valid;
        skel_window_raw_r <= 1'b1;
    end else if (d2_stepA) begin
`ifndef P2I_CORE_FAST
        skel_lit_r <= k2q;
`endif
        skel_window_valid_r <= (k2q_avail >= {3'b000, sizeB});
        skel_window_raw_r <= 1'b0;
    end else if (d2_late_capture) begin
`ifndef P2I_CORE_FAST
        skel_lit_r <= k2q;
`endif
        skel_window_valid_r <= 1'b1;
        skel_window_raw_r <= 1'b0;
    end else if (d2_done) begin
        skel_window_valid_r <= 1'b0;
    end
end

// P2i Lab (eadisp, timing only, 2026-12-17): the displacement of a ModR/M address, registered with the instruction: D2 moved its
// window to the literal, extended it and chose between the entry's literals (four LUTs) in front of the address's sum. D1's
// window holds the opcode, the ModR/M byte, the SIB byte and the displacement in this order at the hand-off: the ModR/M byte
// alone tells where it stands and how long it is. A window that was short of bytes is loaded again from the literal port
// (d2_late_capture), where the literal comes first, as in a kept target's entry. The second literal's clock (phase B) keeps it.
// Without a ModR/M byte nothing reads it. Check "P2I EADISP". +p2i_eadisp_break=N (simulation only, broken versions for it): 1,
// the SIB byte is taken for the displacement's first; 2, a kept target's 8-bit displacement is not extended; 3, a window that was
// short of bytes is not loaded again.
reg  [31:0] skel_disp_r;
logic [1:0] eadisp_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_eadisp_break=%d", eadisp_break_sim)) eadisp_break_sim = 2'd0;
// synthesis translate_on
wire        ead_sib  = addr32 && (modrm[7:6] != 2'b11) && (modrm[2:0] == 3'b100);
wire        ead_one  = (modrm[7:6] == 2'b01);                              // one byte, extended
wire        ead_more = (modrm[7:6] == 2'b10) ||                            // two or four
                       ((modrm[7:6] == 2'b00) &&
                        (addr32 ? ((modrm[2:0] == 3'b101) || ((modrm[2:0] == 3'b100) && (sib_b[2:0] == 3'b101)))
                                : (modrm[2:0] == 3'b110)));
wire [31:0] ead_win  = (ead_sib && (eadisp_break_sim != 2'd1)) ? k1q[55:24] : k1q[47:16];
wire [31:0] ead_raw  = {(ead_more && addr32) ? ead_win[31:16] : {16{ead_one && ead_win[7]}},
                        ead_more ? ead_win[15:8] : {8{ead_one && ead_win[7]}},
                        (ead_more || ead_one) ? ead_win[7:0] : 8'd0};
wire [31:0] ead_late = (skel.lit1_kind == LIT_DISP) ? literal_value(k2q, skel.lit1_size, skel.lit1_sign_extend) : 32'd0;
`ifdef P2I_CORE_FAST
wire [31:0] ead_kept = (dtc_e.k1 == LIT_DISP) ? literal_value(dtc_e.lit, dtc_e.s1, dtc_e.x1 && (eadisp_break_sim != 2'd2)) : 32'd0;
`endif
// P2i Lab (dispsel, timing only, 2026-12-20): the hand-off (behind the issue, behind a load's hit) chose the value too. It is now in the
// enable alone: a window that waits for its bytes (d2_late_capture) and a hand-off never come in the same clock, as the first keeps
// D2. Checks "P2I DISPSEL", "P2I EADISP" (simulation). +p2i_dispsel_break (simulation only, a broken version for them): the late
// window's value is always taken.
logic       dispsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dispsel_break")) dispsel_break_sim = 1'b1;
// synthesis translate_on
wire        ead_lsel = d2_late_capture && !d2_phaseB && (eadisp_break_sim != 2'd3);
`ifdef P2I_CORE_FAST
assign      skl_lt = {ead_lsel, skl_late};                                                   // P2i Lab (litlast)
`endif
always_ff @(posedge clk) begin
`ifdef P2I_CORE_FAST
    if (skl_el[1])                                                                           // (skelen; litlast: skl_en[5] || ead_lsel)
        skel_disp_r <= skl_q[5] ? ead_kept : (ead_lsel || dispsel_break_sim) ? ead_late : ead_raw;
`else
    if (!q_flush && (d1_handoff || ead_lsel))
        skel_disp_r <= (ead_lsel || dispsel_break_sim) ? ead_late : ead_raw;
`endif
end
// synthesis translate_off
always @(posedge clk)
    if (reset_n && !q_flush && d1_handoff && ead_lsel)
        $fatal(1, "P2I DISPSEL MISMATCH: a late literal in the clock of a hand-off (opcode in D2 %02x)", skel.entry.opcode);
// synthesis translate_on
assign d2_disp = skel_disp_r;
// P2i Lab (brdisp, timing only, both cores, 2026-12-24): THE DISPLACEMENT OF A RELATIVE BRANCH, registered with it as that of a ModR/M address is: the target's
// sum (z486.sv, sp_b) and the address of its kept line (prefetch.sv) waited for the window moved to the literal, its length and the entry's choice, five
// gates. The literal stands behind the opcode, or behind both bytes of a 0F 8x taken as one (njcc); the opcode alone tells one byte, extended, from two or
// four. A window that was short of bytes is in skel_lit_r, the literal first (skel_window_raw_r is 0). No kept target is a relative branch.
// Check "P2I BRDISP" (simulation): the entry's displacement, in every clock with such a branch in D2. +p2i_brdisp_break=N (simulation only, broken versions
// for it): 1, the second byte of 0F 8x is taken for the displacement's first; 2, a late window is not asked; 3, one byte is not extended.
logic [1:0] brdisp_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_brdisp_break=%d", brdisp_break_sim)) brdisp_break_sim = 2'd0;
// synthesis translate_on
reg  [31:0] skel_brd_r;
wire        brd_two = (opcode[7:6] == 2'b00) && (brdisp_break_sim != 2'd1);                  // of the branches: 0F 8x
wire        brd_one = opcode[6] && (opcode[4] || !opcode[3] || opcode[1]);                   //   70-7F, E0-E3, EB
wire [31:0] brd_w   = brd_two ? k1q[47:16] : k1q[39:8];
wire        brd_s   = k1q[15] && (brdisp_break_sim != 2'd3);
always_ff @(posedge clk)
`ifdef P2I_CORE_FAST
    if (skl_en[5])                                                                           // (skelen: the displacements' line)
`else
    if (!q_flush && d1_handoff)
`endif
        skel_brd_r <= {{16{data32}} & (brd_one ? {16{brd_s}} : brd_w[31:16]), brd_one ? {8{brd_s}} : brd_w[15:8], brd_w[7:0]};
wire        brd_raw = skel_window_raw_r || (brdisp_break_sim == 2'd2);
assign d2_brd = {brd_raw ? skel_brd_r[31:16] : {16{skel.entry.data32}} & (skel.entry.branch_rel8 ? {16{skel_lit_r[7]}} : skel_lit_r[31:16]),
                 brd_raw ? skel_brd_r[15:8]  : skel.entry.branch_rel8 ? {8{skel_lit_r[7]}} : skel_lit_r[15:8],
                 brd_raw ? skel_brd_r[7:0]   : skel_lit_r[7:0]};
// synthesis translate_off
wire [31:0] p2i_brd_x = skel.entry.branch_rel8 ? {{24{lts_disp[7]}}, lts_disp[7:0]} : lts_disp;
wire [31:0] p2i_brd_w = {{16{skel.entry.data32}} & p2i_brd_x[31:16], p2i_brd_x[15:0]};
reg         p2i_brd_two;
longint     p2i_brd_n [0:3] = '{default: 0};
always @(posedge clk) begin
    if (d1_handoff) p2i_brd_two <= !prefix_0f && (opcode == 8'h0f);
    if (reset_n && skel_v && d2_window_valid && (skel.entry.rel_branch_kind != REL_BRANCH_NONE)) begin
        if (d2_brd !== p2i_brd_w)
            $fatal(1, "P2I BRDISP MISMATCH: a branch's displacement %08x, its entry's %08x (0f %b op %02x, one byte %b, 32 bits %b, window %b)", d2_brd, p2i_brd_w,
                   skel.entry.has_0f, skel.entry.opcode, skel.entry.branch_rel8, skel.entry.data32, skel_window_raw_r);
        if (i_issue) p2i_brd_n[!skel_window_raw_r ? 3 : p2i_brd_two ? 2 : skel.entry.branch_rel8 ? 0 : 1] <= p2i_brd_n[!skel_window_raw_r ? 3 : p2i_brd_two ? 2 : skel.entry.branch_rel8 ? 0 : 1] + 1;
    end
end
final $display("[decoder] brdisp coverage: branches with one byte %0d, with two or four %0d, 0F 8x as one %0d, from a late window %0d", p2i_brd_n[0], p2i_brd_n[1], p2i_brd_n[2], p2i_brd_n[3]);
// synthesis translate_on
// synthesis translate_off
longint p2i_ead_n = 0, p2i_ead_b_n = 0, p2i_ead_l_n = 0;
always @(posedge clk) begin
    if (reset_n && skel_v && d2_window_valid && skel.entry.has_modrm && !skel.entry.has_moffs &&
        !(skel.entry.has_0f && (skel.entry.opcode[7:3] == 5'b00100)) &&                    // (crmod: no address)
        (skel_disp_r !== d2_final.entry.displacement))
        $fatal(1, "P2I EADISP MISMATCH: displacement %08x, the instruction's %08x (opcode %02x modrm %02x sib %02x, 32-bit %b, phase B %b)",
               skel_disp_r, d2_final.entry.displacement, skel.entry.opcode, skel.entry.modrm, skel.entry.sib, skel.entry.addr32, d2_phaseB);
    if (reset_n && i_issue && skel.entry.has_modrm && (skel_disp_r != 32'd0)) begin
        p2i_ead_n <= p2i_ead_n + 1;
        if (d2_phaseB) p2i_ead_b_n <= p2i_ead_b_n + 1;
    end
    if (reset_n && !q_flush && !d1_handoff && d2_late_capture && !d2_phaseB && (skel.lit1_kind == LIT_DISP)) p2i_ead_l_n <= p2i_ead_l_n + 1;
end
final $display("[decoder] eadisp coverage: issues with a displacement %0d, behind a second literal %0d, loaded late %0d",
               p2i_ead_n, p2i_ead_b_n, p2i_ead_l_n);
// synthesis translate_on

// Literal capture does not change structural EA fields; use the selectors and
// segment index registered at the D1 handoff directly.
dec_entry_t push_entry;
always_comb begin
    // Literal capture changes only these two fields. Keep the full structural
    // entry out of the phase-B mux so its EA and recipe controls remain direct
    // registered skeleton outputs.
    push_entry = skel.entry;
    push_entry.immediate = lts_imm;                                                     // (lits)
    push_entry.displacement = lts_disp;
    // Literals do not affect recipe register dependencies. Use the registered
    // D1 skeleton so a second literal phase cannot enter this hazard path.
    push_entry.recipe_gpr_read_mask = recipe_read_mask(skel.entry) |
                                      cmpd_read_mask(skel.entry);   // P2i Lab (cmpd)
end

assign d2_entry = push_entry;
assign d2_push  = d2_complete;
// synthesis translate_off
// P2i Lab (d2pre): "P2I D2PRE MISMATCH": the class registers are those of the instruction in D2
always @(posedge clk)
    if (reset_n && skel_v && (skel_cls !== issue_class(skel.entry)))
        $fatal(1, "P2I D2PRE MISMATCH: class %h, the instruction's %h (0f %b op %02x modrm %02x entry %03x)", skel_cls,
               issue_class(skel.entry), skel.entry.has_0f, skel.entry.opcode, skel.entry.modrm, skel.entry.entry_point);
// synthesis translate_on
assign i_bus = push_entry;
assign decq_empty = !skel_v;

// Port B reads the incoming skeleton's entry word on the edge it is loaded,
// so the word is resident for the instruction's whole D2 residency.
assign pb_load = d1_handoff;
assign pb_load_ns = d1_preread_handoff;                                           // P2i Lab (pbok)
`ifdef P2I_CORE_FAST
`Z486_KEEP_NODE wire [11:0] pb_entry_g = skl_q[7] ? dtc_e.entry_point : als_go ? als_ep : struct_work_raw.entry.entry_point;    // P2i Lab (dtc, skelen, entflat)
`Z486_KEEP_NODE wire [11:0] pb_entry_k = skl_q[7] ? dtc_e.entry_point : als_go ? als_ep : struct_work_raw.entry.entry_point;    // P2i Lab (romhalf)
assign pb_entry = pb_entry_g;
`else
`Z486_KEEP_NODE wire [11:0] pb_entry_g = handoff_d2.entry.entry_point;                                                          // P2i Lab (romhalf)
`Z486_KEEP_NODE wire [11:0] pb_entry_k = handoff_d2.entry.entry_point;
assign pb_entry = pb_entry_g;
`endif
assign pb_entry_h = pb_entry_k;

`ifdef P2I_CORE_FAST
// P2i Lab (dtc): the writes. The first instruction in D2 after a flush that took its line from the target lines and
// found no entry for it: in its first clock there, while its literal window is the one D1 had. dtc_wt_r: the flush's
// target (the read of a branch behind the flushing one may have changed dtc_t in that very clock). dtc_kw_r, dtc_clr_i:
// not when another line has taken the place of the target's since the read (every line counts in the clock of the read).
// The end of an entry (dtc_clr) goes first: a write that it stops is lost when the instruction issues in that clock.
reg              dtc_pend_r;
reg              dtc_kw_r;
reg  [11:0]      dtc_wt_r;
reg              skel_d_r;              // D2's instruction was decoded with CS.D
reg              skel_pe_r;             //   and with pe_enable
reg              dtx_two_r;             // P2i Lab (dtx): the flush took both lines
assign           dtx_kw = dtc_kw_r;
logic            dtx_off_d_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_dtx_off")) dtx_off_d_sim = 1'b1;
// synthesis translate_on
wire [4:0]       dtc_we_end = {1'b0, dtc_wt_r[3:0]} + skel.entry.length;
wire             dtx_cross = dtc_we_end[4] && (dtc_we_end[3:0] != 4'd0);
wire             dtc_try = dtc_pend_r && skel_v && skel_window_valid_r && skel_window_raw_r && !fast_off &&
                           (skel.entry.rel_branch_kind == REL_BRANCH_NONE) && !skel.entry.loop1 &&
                           !(skel.entry.has_0f && (skel.entry.opcode[7:3] == 5'b00100)) &&
                           !(skel.entry.length[4] && !len15_off_sim) &&                                   // (len15: not one that faults)
                           (!dtx_cross || (dtx_two_r && !dtx_off_d_sim));
wire             dtc_end_now = dtc_clr && (dtc_break_sim != 4'd1);
wire             dtc_we  = dtc_try && !dtc_end_now;                         // (dtc2: an entry; its end is a write beside it)
wire [7:0]       dtc_wa  = dtc_end_now ? dtc_clr_i : dtc_wt_r[11:4];        // the line of either
dtc_ent_t        dtc_wd;
always_comb begin
    dtc_wd.x = dtx_cross;
    dtc_wd.t = dtc_wt_r[2:0];
    dtc_wd.d = skel_d_r;
    dtc_wd.pe = skel_pe_r;
    dtc_wd.e = dtc_we_end;
    dtc_wd.lit_off = skel_lit_off;
    dtc_wd.lit = skel_raw_lit_win;
    dtc_wd.k1 = skel.lit1_kind;
    dtc_wd.k2 = skel.lit2_kind;
    dtc_wd.s1 = skel.lit1_size;
    dtc_wd.s2 = skel.lit2_size;
    dtc_wd.x1 = skel.lit1_sign_extend;
    dtc_wd.x2 = skel.lit2_sign_extend;
    dtc_wd.m1 = skel.lit1_mirror_disp;
    dtc_wd.fit = skel.fields_fit;
    dtc_wd.opcode = skel.entry.opcode;
    dtc_wd.modrm = skel.entry.modrm;
    dtc_wd.sib = skel.entry.sib;
    dtc_wd.has_modrm = skel.entry.has_modrm;
    dtc_wd.has_sib = skel.entry.has_sib;
    dtc_wd.has_0f = skel.entry.has_0f;
    dtc_wd.has_rep = skel.entry.has_rep;
    dtc_wd.prefix_count = skel.entry.prefix_count;
    dtc_wd.entry_point = skel.entry.entry_point;
    dtc_wd.ucode_action = skel.entry.ucode_action;
    dtc_wd.boundary_action = skel.entry.boundary_action;
    dtc_wd.data32 = skel.entry.data32;
    dtc_wd.addr32 = skel.entry.addr32;
    dtc_wd.rep_lock = skel.entry.rep_lock;
    dtc_wd.seg = skel.entry.seg;
    dtc_wd.length = skel.entry.length;
    dtc_wd.has_moffs = skel.entry.has_moffs;
    dtc_wd.vipt_alu = skel.entry.vipt_alu;
    dtc_wd.vipt_cmpf = skel.entry.vipt_cmpf;
    dtc_wd.vipt_rev = skel.entry.vipt_rev;
    dtc_wd.vipt_imm = skel.entry.vipt_imm;
    dtc_wd.vipt_srcreg = skel.entry.vipt_srcreg;
    dtc_wd.vipt_st = skel.entry.vipt_st;
    dtc_wd.vipt_kcf = skel.entry.vipt_kcf;
    dtc_wd.sh1w = skel.entry.sh1w;
    dtc_wd.shl1 = skel.entry.shl1;
    dtc_wd.cmptest_is_cmp = skel.entry.cmptest_is_cmp;
    dtc_wd.port_io = skel.entry.port_io;
    dtc_wd.ind_is_ea = skel.entry.ind_is_ea;
    dtc_wd.branch_condition = skel.entry.branch_condition;
    dtc_wd.repeat_kind = skel.entry.repeat_kind;
    dtc_wd.decoded_alu_op = skel.entry.decoded_alu_op;
    dtc_wd.operand_size = skel.entry.operand_size;
    dtc_wd.source_size = skel.entry.source_size;
    dtc_wd.mul_signed = skel.entry.mul_signed;
    dtc_wd.div_quotient_zf = skel.entry.div_quotient_zf;
    dtc_wd.flag_op = skel.entry.flag_op;
    dtc_wd.shift_is_double = skel.entry.shift_is_double;
    dtc_wd.shift_right = skel.entry.shift_right;
    dtc_wd.shift_operation = skel.entry.shift_operation;
    dtc_wd.stack_op = skel.entry.stack_op;
    dtc_wd.stack_dir = skel.entry.stack_dir;
    dtc_wd.src_reg_sel = skel.entry.src_reg_sel;
    dtc_wd.dst_reg_sel = skel.entry.dst_reg_sel;
    dtc_wd.seg_reg_sel = skel.entry.seg_reg_sel;
    dtc_wd.ea_base_onehot = skel.entry.ea_base_onehot;
    dtc_wd.ea_index_onehot = skel.entry.ea_index_onehot;
    dtc_wd.ea_complex = skel.entry.ea_complex;
    dtc_wd.ea_uses_post_pop_esp = skel.entry.ea_uses_post_pop_esp;
    dtc_wd.mem_seg = skel.entry.mem_seg;
    dtc_wd.recipe = skel.entry.recipe;
    dtc_wd.recipe_early = skel.entry.recipe_early;
end
wire [DTC_W-1:0] dtc_wq = dtc_wd;
`Z486_BLOCK_RAM reg [DTC_W-1:0] dtc_ram [0:511];
always_ff @(posedge clk) begin
    if (dtc_we)
        dtc_ram[dtc_wt_r[11:3]] <= dtc_wq;
    if (dtc_rd)
        dtc_q <= dtc_ram[dtc_ra];
end
// P2i Lab (dtc2): which entries count, a bit for each line and half
`Z486_BLOCK_RAM reg dtc_v0_ram [0:255];
`Z486_BLOCK_RAM reg dtc_v1_ram [0:255];
wire dtc_v0_we = dtc_end_now || (dtc_try && (!dtc_wt_r[3] || dtc2_off_sim));
wire dtc_v1_we = (dtc_end_now && !dtc2_break_sim) || (dtc_try && !dtc_end_now && (dtc_wt_r[3] || dtc2_off_sim));
always_ff @(posedge clk) begin
    if (dtc_v0_we)
        dtc_v0_ram[dtc_wa] <= !dtc_end_now && !dtc_wt_r[3];
    if (dtc_rd)
        dtc_v0_q <= dtc_v0_ram[dtc_ra[8:1]];
end
always_ff @(posedge clk) begin
    if (dtc_v1_we)
        dtc_v1_ram[dtc_wa] <= !dtc_end_now && dtc_wt_r[3];
    if (dtc_rd)
        dtc_v1_q <= dtc_v1_ram[dtc_ra[8:1]];
end
wire dtc_clr_t = dtc_end_now && (dtc_clr_i == dtc_t[11:4]);
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        dtc_rd_r <= 1'b0;
        dtc_kw_r <= 1'b0;
        dtc_pend_r <= 1'b0;
        dtc_wt_r <= 12'd0;
        dtx_two_r <= 1'b0;
        skel_d_r <= 1'b0;
        skel_pe_r <= 1'b0;
    end else begin
        if (dtc_rd)
            dtc_rd_r <= dtc_rel;
        dtc_kw_r <= dtc_rd ? dtc_end_now : (dtc_kw_r || dtc_clr_t);
        if (q_flush) begin
            dtc_wt_r <= dtc_t;
            dtx_two_r <= dtx_two;
            dtc_pend_r <= dtc_hit && dtc_rd_r && !dtc_sel && !dtc_kw_r && !dtc_clr_t && !dtc_off_sim;
        end else if (i_issue || (dtc_try && !dtc_end_now) || (dtc_end_now && (dtc_clr_i == dtc_wt_r[11:4])))
            dtc_pend_r <= 1'b0;
        if (d1_handoff) begin
            skel_d_r <= code32_r;
            skel_pe_r <= pe_enable;
        end
    end
end
// synthesis translate_off
// P2I SKELEN: every register of D2 against the former statements. The references count from their first load on (a state just loaded).
// The upper half of the window only while the literals come from it: an entry that ends (dtc_end_now) keeps none, and dtc_try asks for skel_window_raw_r itself.
decoder_work_t p2i_ske_w;
iss_class_t    p2i_ske_c;
logic [4:0]    p2i_ske_o;
logic [31:0]   p2i_ske_l, p2i_ske_h, p2i_ske_d;
logic [1:0]    p2i_ske_f;
logic          p2i_ske_on = 1'b0, p2i_ske_hon = 1'b0;
longint        p2i_ske_n[4];
initial for (int k = 0; k < 4; k++) p2i_ske_n[k] = 0;
always @(posedge clk) if (reset_n) begin
    if (q_flush) begin
        p2i_ske_on <= 1'b1;
        p2i_ske_w <= dtc_work; p2i_ske_c <= issue_class(dtc_work.entry); p2i_ske_o <= dtc_e.lit_off; p2i_ske_l <= dtc_e.lit; p2i_ske_d <= ead_kept;
        if (dtc_take) p2i_ske_n[2] <= p2i_ske_n[2] + 1;
    end else if (d1_handoff) begin
        p2i_ske_on <= 1'b1; p2i_ske_hon <= 1'b1;
        p2i_ske_w <= handoff_d2; p2i_ske_c <= issue_class(handoff_d2.entry); p2i_ske_o <= handoff_lit_off; p2i_ske_l <= k1q[31:0];
        p2i_ske_h <= k1q[63:32]; p2i_ske_f <= handoff_raw_lit_off; p2i_ske_d <= ead_raw;
        if (skel_v) p2i_ske_n[1] <= p2i_ske_n[1] + 1; else p2i_ske_n[0] <= p2i_ske_n[0] + 1;
    end else if (d2_stepA || d2_late_capture) begin
        p2i_ske_l <= k2q;
        if (ead_lsel) p2i_ske_d <= ead_late;
        p2i_ske_n[3] <= p2i_ske_n[3] + 1;
    end
    if (p2i_ske_on && skel_v && (d2pre_break_sim == 2'd0) && (eadisp_break_sim == 2'd0) && !dispsel_break_sim &&
        ((skel !== p2i_ske_w) || (skel_cls !== p2i_ske_c) || (skel_lit_off !== p2i_ske_o) || (skel_lit_r !== p2i_ske_l) || (skel_disp_r !== p2i_ske_d) ||
         (p2i_ske_hon && skel_window_raw_r && ((skel_raw_hi_r !== p2i_ske_h) || (skel_raw_lit_off_r !== p2i_ske_f)))))
        $fatal(1, "P2I SKELEN MISMATCH: D2's registers: fields %b class %b literals %b %b %b displacement %b (op %02x, before %02x)", skel !== p2i_ske_w,
               skel_cls !== p2i_ske_c, skel_lit_off !== p2i_ske_o, skel_lit_r !== p2i_ske_l, skel_raw_hi_r !== p2i_ske_h, skel_disp_r !== p2i_ske_d,
               skel.entry.opcode, p2i_ske_w.entry.opcode);
end
final $display("[decoder] skelen coverage: hand-offs into an empty D2 %0d, behind an issue %0d, kept targets %0d, late literals %0d", p2i_ske_n[0], p2i_ske_n[1],
               p2i_ske_n[2], p2i_ske_n[3]);
// synthesis translate_on
// synthesis translate_off
// P2I DTC (a): what a write keeps is what D2 holds (the fields that nothing reads behind D1 apart).
dtc_ent_t      p2i_dtc_e2;
decoder_work_t p2i_dtc_ref;
always_comb begin
    p2i_dtc_ref = skel;
    p2i_dtc_ref.need_sib = 1'b0;
    p2i_dtc_ref.body_len = 5'd0;
    p2i_dtc_ref.adv_len = 5'd0;
    p2i_dtc_ref.entry.imm_size = 3'd0;
    p2i_dtc_ref.entry.has_d_bit = 1'b0;
    p2i_dtc_ref.entry.has_embedded_register = 1'b0;
    p2i_dtc_ref.entry.has_w_bit = 1'b0;
    p2i_dtc_ref.entry.is_pushpop_seg = 1'b0;
    p2i_dtc_ref.entry.update_flags = 1'b0;
    p2i_dtc_ref.entry.branch_rel8 = 1'b0;
end
reg            p2i_dtc_wr_r = 1'b0;             // one clock behind a write: read back as a use would
reg  [8:0]     p2i_dtc_wa_r;
longint        p2i_dtc2_n = 0;                    // (dtc2) decoded targets taken while the line's other half has one too
decoder_work_t p2i_dtc_ref_r;
decoder_work_t p2i_dtc_bk;
longint p2i_dtc_nw = 0, p2i_dtc_nu = 0, p2i_dtc_nc = 0, p2i_dtc_nt = 0, p2i_dtc_nl = 0;
longint p2i_dtx_nw = 0, p2i_dtx_nu = 0, p2i_dtx_ne = 0, p2i_dtx_np = 0;
dtc_ent_t p2i_dtx_old0, p2i_dtx_old1;                                              // (dtc2) the entries that a line ends
assign  p2i_dtx_old0 = dtc_ram[{dtc_clr_i, 1'b0}];
assign  p2i_dtx_old1 = dtc_ram[{dtc_clr_i, 1'b1}];
wire [1:0] p2i_dtx_ov = {dtc_v1_ram[dtc_clr_i], dtc_v0_ram[dtc_clr_i]}, p2i_dtx_ox = {p2i_dtx_old1.x, p2i_dtx_old0.x};
always @(posedge clk) begin
    p2i_dtc_wr_r <= reset_n && dtc_try && !dtc_end_now;
    p2i_dtc_wa_r <= dtc_wt_r[11:3];
    p2i_dtc_ref_r <= p2i_dtc_ref;
    if (reset_n) begin
        if (dtc_try && !dtc_end_now) p2i_dtc_nw <= p2i_dtc_nw + 1;
        if (dtc_try && dtc_end_now && i_issue) p2i_dtc_nl <= p2i_dtc_nl + 1;
        if (dtc_try && !dtc_end_now && dtx_cross) p2i_dtx_nw <= p2i_dtx_nw + 1;
        if (dtc_take && dtx_x) p2i_dtx_nu <= p2i_dtx_nu + 1;
        if (dtc_end_now) p2i_dtx_ne <= p2i_dtx_ne + $countones(p2i_dtx_ov & p2i_dtx_ox);
        if (dtc_end_now) p2i_dtx_np <= p2i_dtx_np + $countones(p2i_dtx_ov & ~p2i_dtx_ox);
        if (dtc_take && dtc_v0_q && dtc_v1_q) p2i_dtc2_n <= p2i_dtc2_n + 1;
        if (dtc_take) p2i_dtc_nu <= p2i_dtc_nu + 1;
        if (dtc_end_now) p2i_dtc_nc <= p2i_dtc_nc + 1;
        if (q_flush && dtc_hit && dtc_rd_r) p2i_dtc_nt <= p2i_dtc_nt + 1;
        if (dtc_take && ((dtc_work.entry.displacement != 32'd0) || (dtc_work.entry.immediate != 32'd0)))
            $fatal(1, "P2I DTC (a): a literal before D2 captures it");
        if (skel_window_raw_r && d2_phaseB)
            $fatal(1, "P2I DTC (a): the raw window in phase B");
    end
end
assign p2i_dtc_e2 = dtc_ram[p2i_dtc_wa_r];
assign p2i_dtc_bk = dtc_unpack(p2i_dtc_e2);
always @(posedge clk)
    if (reset_n && p2i_dtc_wr_r && (p2i_dtc_bk !== p2i_dtc_ref_r))
        $fatal(1, "P2I DTC (a): op %02x modrm %02x 0f %b: the entry kept is not what D2 holds", p2i_dtc_ref_r.entry.opcode,
               p2i_dtc_ref_r.entry.modrm, p2i_dtc_ref_r.entry.has_0f);
final $display("[z486] dtc coverage: taken relative branches to a kept line %0d, with their target's instruction decoded %0d; entries written %0d (lost %0d), ended %0d (%0d bits each)",
               p2i_dtc_nt, p2i_dtc_nu, p2i_dtc_nw, p2i_dtc_nl, p2i_dtc_nc, DTC_W);
final $display("[z486] dtc2 coverage: decoded targets taken in a line whose other half has one too %0d", p2i_dtc2_n);
final $display("[z486] dtx coverage: instructions across two lines kept decoded %0d, taken %0d; valid entries ended: across two lines %0d, others %0d",
               p2i_dtx_nw, p2i_dtx_nu, p2i_dtx_ne, p2i_dtx_np);
// synthesis translate_on
`endif

assign pop_now = d2_done;
// P2i Lab (len15): bit 4 is only there for an instruction that is too long: its issue takes 0 to 11 bytes from the queue, which holds 17,
// and its fault empties the queue
assign pop_len = {skel.entry.length[4] && len15_off_sim, skel.entry.length[3:0]};

// synthesis translate_off
// Focused recipe legality checks. The generated inventory is authoritative;
// these assertions verify that its early role agrees with its hazard metadata.
// P2i Lab (sh1c): a one-word shift is specified as 0F9 / 105 with multi_ustep clear (z486_pkg.sv
// sh1c_spec_*; the identity for every other entry and in the other cores).
wire [2:0] push_recipe_early = recipe_early_kind(sh1c_spec_ep(push_entry));
recipe_meta_t push_recipe_fc;
assign push_recipe_fc = sh1c_spec_recipe(push_entry);
reg recipe_cov_en = 1'b0;
initial recipe_cov_en = $test$plusargs("recipe_cov");
// The decode-ROM recipe (gen_recipe_rom.py) must equal the specification.
always @(posedge clk) begin
    if (reset_n && d2_done && !push_entry.length[4] &&                          // (len15)
        ((push_entry.recipe !== push_recipe_fc) ||
         (push_entry.recipe_early !== push_recipe_early) ||
         (push_entry.ucode_action !== recipe_action(sh1c_spec_ep(push_entry))) ||
         (push_recipe_fc.hardwired &&
          (push_entry.recipe_gpr_read_mask !==
           (recipe_gpr_read_mask(sh1c_spec_entry(push_entry)) | cmpd_read_mask(push_entry) |
            loop1_spec_mask(push_entry))))))
        $fatal(1, "decode-ROM recipe mismatch: entry=%03x opcode=%02x modrm=%02x 0f=%b rl=%0d rom=%04x/%0d/%0d/%02x spec=%04x/%0d/%0d/%02x",
               push_entry.entry_point, push_entry.opcode, push_entry.modrm,
               push_entry.has_0f, push_entry.rep_lock, push_entry.recipe,
               push_entry.recipe_early, push_entry.ucode_action,
               push_entry.recipe_gpr_read_mask, push_recipe_fc, push_recipe_early,
               recipe_action(sh1c_spec_ep(push_entry)),
               recipe_gpr_read_mask(sh1c_spec_entry(push_entry)));
end
always @(posedge clk) begin
    if (reset_n && d2_done && !push_entry.length[4] && push_recipe_fc.hardwired) begin
        if (push_recipe_early == RECIPE_EARLY_SEQ)
            $fatal(1, "hardwired recipe missing: entry=%03x opcode=%02x modrm=%02x 0f=%b",
                   push_entry.entry_point, push_entry.opcode, push_entry.modrm,
                   push_entry.has_0f);
        unique case (push_recipe_early)
            RECIPE_EARLY_NONE:
                if (push_recipe_fc.uses_ea || push_recipe_fc.br_rel)
                    $fatal(1, "hardwired recipe NONE role mismatch: entry=%03x fc=%04x",
                           push_entry.entry_point, push_recipe_fc);
            RECIPE_EARLY_EA, RECIPE_EARLY_LOAD, RECIPE_EARLY_STORE,
            RECIPE_EARLY_RMW, RECIPE_EARLY_STACK:
                if (!push_recipe_fc.uses_ea)
                    $fatal(1, "hardwired recipe address role mismatch: entry=%03x kind=%0d fc=%04x",
                           push_entry.entry_point, push_recipe_early, push_recipe_fc);
            RECIPE_EARLY_BRANCH:
                if (!push_recipe_fc.br_rel)
                    $fatal(1, "hardwired recipe branch role mismatch: entry=%03x fc=%04x",
                           push_entry.entry_point, push_recipe_fc);
            default:
                $fatal(1, "hardwired recipe invalid early kind: entry=%03x kind=%0d",
                       push_entry.entry_point, push_recipe_early);
        endcase
        if (recipe_cov_en)
            $display("RECIPE_COV entry=%03x kind=%0d opcode=%02x modrm=%02x fc=%04x",
                     push_entry.entry_point, push_recipe_early,
                     push_entry.opcode, push_entry.modrm, push_recipe_fc);
    end
end

reg D1_EVT = 1'b0;
initial if ($test$plusargs("pf_cur")) D1_EVT = 1'b1;
always @(posedge clk) begin
    if (D1_EVT && d1_handoff)
        $display("%0t D1HO op=%02x modrm=%02x len=%0d adv=%0d(sib=%b slen=%0d) litoff=%0d A=%0d/%0d B=%0d/%0d pcnt=%0d 0f=%b",
                 $time, handoff_work.entry.opcode, handoff_work.entry.modrm,
                 handoff_work.entry.length, k1p_adv, struct_work.need_sib, struct_len,
                 handoff_lit_off, handoff_work.lit1_kind, handoff_work.lit1_size,
                 handoff_work.lit2_kind, handoff_work.lit2_size,
                 prefix_count, prefix_0f);
    if (D1_EVT && d2_done)
        $display("%0t D2DN op=%02x len=%0d imm=%08x disp=%08x phB=%b",
                 $time, push_entry.opcode, push_entry.length,
                 push_entry.immediate, push_entry.displacement, d2_phaseB);
end
always @(posedge clk) begin
    if (reset_n && d1_handoff && (handoff_raw_lit_off_w[4:2] != 3'b000))
        $fatal(1, "D1: raw literal offset exceeds opcode window: off=%0d op=%02x",
               handoff_raw_lit_off_w, handoff_work.entry.opcode);
    // The literal plan must tile the instruction exactly: pop_len bytes =
    // struct bytes (k2p_off) + literal bytes.
    if (reset_n && skel_v &&
        ({1'b0, skel.entry.length} !==
         {1'b0, skel_lit_off} + {3'b000, skel.lit1_size} + {3'b000, skel.lit2_size}))
        $fatal(1, "D2: literal plan does not tile: len=%0d k2p_off=%0d A=%0d B=%0d",
               skel.entry.length, skel_lit_off, skel.lit1_size, skel.lit2_size);
    if (reset_n && d2_phaseB && !skel_v)
        $fatal(1, "D2: phase B with no skeleton");
end
// synthesis translate_on

// JMP/CALL rel is unconditionally taken, so its speculative fall-through prefetch is always wasted.
function automatic logic entry_jmp_call(input dec_entry_t e);
    entry_jmp_call = (e.rel_branch_kind == REL_BRANCH_JMP) ||
                     (e.rel_branch_kind == REL_BRANCH_CALL);
endfunction

// P2i Lab (bjcc), Fast core only, 2026-12-04: a BACKWARD Jcc (the branch of a loop, nearly
// always taken) stops the sequential prefetch as JMP / CALL rel do. Without it, the sequential
// fetch launched in the Jcc's D1 cycle holds the fetch port when D2 asks for the target line
// (spec_pend): a taken loop branch costs 5 cycles where a JMP costs 3 or 4. A forward Jcc keeps
// fetching ahead. Only the prefetch timing changes, never what is decoded or executed.
// The sign of the displacement is in the D1 window (prefixes and 0F are consumed before the
// handoff, so byte 0 is the opcode): rel8 bit 15, rel16 bit 23, rel32 bit 39. It is used only
// when the whole instruction is in view (the same condition as the D1 term below); the D2 term
// uses the value registered at the handoff. Checked in simulation below ("P2I BJCC").
logic bjcc_off_sim = 1'b0;
logic bjcc_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_bjcc_off")) bjcc_off_sim = 1'b1;
initial if ($test$plusargs("p2i_bjcc_break")) bjcc_break_sim = 1'b1;   // broken on purpose: rel8 bit 14
// synthesis translate_on
// P2i Lab (bjh), Fast core only, 2026-12-09: a direction hint for Jccs. 256 3-bit counters (bjh2,
// below) indexed by the Jcc opcode's linear bits 9:2 (bjh_ridx from prefetch.sv: registers), read in D1 and
// written by z486.sv one clock after the Jcc's branch uStep (the outcome branch_redirect). A Jcc whose
// counter is below 2 (predicted not taken) does not halt the sequential prefetch (bjcc) and asks for
// no target line (z486.sv pf_spec_req, through skel_bjh_nt); taken after all, its flush fetches the
// target as a miss. Only the prefetch timing changes, never what is decoded or executed. The table
// starts weakly taken (2: the former behaviour) and a reset leaves it as it is (timing only).
// +p2i_bjh_off (simulation only): no hint (the former cycles exactly; the table still updates);
// +p2i_bjh_flip (simulation only, broken on purpose): the hint inverted (z486.sv's check (b) stops it).
logic bjh_off_sim = 1'b0;
logic bjh_flip_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_bjh_off")) bjh_off_sim = 1'b1;
initial if ($test$plusargs("p2i_bjh_flip")) bjh_flip_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
// P2i Lab (njcc): a pair 0F 8x has its displacement one byte further: rel16 bit 31, rel32 bit 47
wire d1_jcc_sign = prefix_0f ? (data32 ? k1q[39] : k1q[23]) :
                   njcc_row ? (njcc_brk2_sim ? k1q[23] : (data32 ? k1q[47] : k1q[31])) :
                   (bjcc_break_sim ? k1q[14] : k1q[15]);
// P2i Lab (bjhram, space only, 2026-12-23): the counters stand in a memory block of the device (MLAB, read without a clock, as the TLB's
// copies in paging_tlb.sv) instead of 128 registers with their 64:1 selects. Bit 1 is kept inverted: the block starts at zero, which is
// then "weakly taken", as before. In the clock behind a counter's write its read is not timed against that write (no_rw_check): bjhrw, below.
// P2i Lab (bjh2, 2026-12-30): the counters are 256 (linear bits 9:2; there were 64), and each has six states (bjh3; z486.sv, bjh_step): a taken jump
// goes one up to 5, one that is not taken goes one down to 0. 4 and 5 say "taken": the hint and the strong guess of brt1, which turns the front end before the jump
// is decided, are the same bit. (Measured clock by clock in Quake, DOOM, 3DBench and Windows 95: a strong guess that comes true saves 0.6 to 1 clock, a wrong one
// costs 1.0 to 1.4, so it pays from 60 % taken on; bjh2, one day older, asked for four in a row.) +p2i_bjh2_off (simulation only): the former 64 counters of two
// bits, the former cycles exactly.
`Z486_DISTRIBUTED_RAM logic [2:0] bjh_ctr [0:255];
logic bjh2_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_bjh2_off")) bjh2_off_sim = 1'b1;
// synthesis translate_on
// synthesis translate_off
initial for (int k = 0; k < 256; k++) bjh_ctr[k] = 3'd0;     // weakly taken at power-up
// synthesis translate_on
always_ff @(posedge clk) if (bjh_we) bjh_ctr[bjh_widx] <= {bjh_wctr[2], !bjh_wctr[1], bjh_wctr[0]};
// P2i Lab (bjhrw, a correction, 2026-12-28): not in the clock behind its write. "Either value" was not the whole truth: the hint goes into six registers at the
// same clock edge (the fetch that leaves, the D2 instruction's marks ..), and a value that comes late may reach some of them only. The counter written at the last
// clock edge comes from its copy in registers. The simulation's cycles are the same (it gave the new value at once). Check "P2I BJHRW": the hint against a plain
// table; in simulation the memory's own output is inverted in that clock. +p2i_bjhrw_off, +p2i_bjhrw_break=1..2 (simulation only).
logic       bjhrw_off_sim = 1'b0;
logic [1:0] bjhrw_break_sim = 2'd0;
logic       bjh_soon_sim = 1'b0;                      // simulation only: this counter was written at the last clock edge
// synthesis translate_off
initial if ($test$plusargs("p2i_bjhrw_off")) bjhrw_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_bjhrw_break=%d", bjhrw_break_sim)) bjhrw_break_sim = 2'd0;
// synthesis translate_on
reg         bjh_new_r;
reg   [7:0] bjh_nidx_r;
reg   [2:0] bjh_nval_r;
always_ff @(posedge clk) begin
    bjh_new_r  <= bjh_we;
    bjh_nidx_r <= bjh_widx;
    bjh_nval_r <= {bjh_wctr[2], !bjh_wctr[1], bjh_wctr[0]};
end
wire        bjh_fresh = bjh_new_r && ((bjh_nidx_r == bjh_ridx) || (bjhrw_break_sim == 2'd2)) && !bjhrw_off_sim && (bjhrw_break_sim != 2'd1);
wire  [2:0] d1_bjh_raw = bjh_fresh ? bjh_nval_r : (bjh_ctr[bjh_ridx] ^ {3{bjh_soon_sim}});
// synthesis translate_off
logic       p2i_bw_we_r = 1'b0;
logic [7:0] p2i_bw_ix_r = 8'd0;
logic [2:0] p2i_bw_t [0:255];
logic [2:0] p2i_bw_o_r = 3'd0;                        // what stood there before the write
longint     p2i_bw_n [0:2] = '{default: 0};
initial for (int k = 0; k < 256; k++) p2i_bw_t[k] = 3'd0;
always_ff @(posedge clk) begin
    p2i_bw_we_r <= bjh_we;
    p2i_bw_ix_r <= bjh_widx;
    if (bjh_we) begin
        p2i_bw_t[bjh_widx] <= {bjh_wctr[2], !bjh_wctr[1], bjh_wctr[0]};
        p2i_bw_o_r <= p2i_bw_t[bjh_widx];
    end
end
always_comb bjh_soon_sim = !bjhrw_off_sim && p2i_bw_we_r && (p2i_bw_ix_r == bjh_ridx);
always @(posedge clk) if (reset_n && (d1_issue_entry.rel_branch_kind == REL_BRANCH_JCC) && d1_handoff) begin
    p2i_bw_n[0] <= p2i_bw_n[0] + 1;
    if (p2i_bw_we_r && (p2i_bw_ix_r == bjh_ridx)) begin
        p2i_bw_n[1] <= p2i_bw_n[1] + 1;
        if (p2i_bw_o_r[1] != p2i_bw_t[bjh_ridx][1]) p2i_bw_n[2] <= p2i_bw_n[2] + 1;
    end
    if (d1_bjh_raw !== p2i_bw_t[bjh_ridx])
        $fatal(1, "P2I BJHRW MISMATCH: the hint's counter %02x reads %b, it is %b (written at the last edge %b)", bjh_ridx, d1_bjh_raw, p2i_bw_t[bjh_ridx], p2i_bw_we_r);
end
final $display("[decoder] bjhrw coverage: conditional jumps leaving D1 %0d, in the clock behind their counter's write %0d, with another direction than before it %0d", p2i_bw_n[0], p2i_bw_n[1],
               p2i_bw_n[2]);
// synthesis translate_on
wire [2:0] d1_bjh_ctr = {d1_bjh_raw[2], !d1_bjh_raw[1], d1_bjh_raw[0]};
wire       d1_bjh_str = bjh2_off_sim ? (d1_bjh_ctr == 3'd3) : d1_bjh_ctr[2];           // (bjh3: the strong guess)
wire d1_is_jcc = (d1_issue_entry.rel_branch_kind == REL_BRANCH_JCC);
wire d1_bjh_nt = !bjh_off_sim && ((bjh2_off_sim ? d1_bjh_ctr[1] : d1_bjh_ctr[2]) == bjh_flip_sim);
wire d1_jcc_back = !bjcc_off_sim && d1_is_jcc && d1_jcc_sign && !d1_bjh_nt;
logic skel_jcc_back_r;   // the D2 instruction is a backward Jcc (loaded with skel)
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n)
        skel_jcc_back_r <= 1'b0;
    else if (q_flush)
        skel_jcc_back_r <= 1'b0;
    else if (d1_handoff)
        skel_jcc_back_r <= d1_jcc_back && (k1q_avail >= {1'b0, handoff_adv});
end
logic [10:0] skel_bjh_r;    // P2i Lab (bjh): the D2 instruction's {index, counter} as read in D1
logic       skel_bjh_nt_r;  //   the D2 instruction is a Jcc predicted not taken
always_ff @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        skel_bjh_r <= 11'd0;
        skel_bjh_nt_r <= 1'b0;
    end else if (q_flush)
        skel_bjh_nt_r <= 1'b0;
    else if (d1_handoff) begin
        skel_bjh_r <= {bjh_ridx, d1_bjh_ctr};
        skel_bjh_nt_r <= d1_is_jcc && d1_bjh_nt;
    end
end
// P2i Lab (brt1; z486.sv): JMP rel, or a Jcc with a strong guess (bjh2), without a prefix, all its bytes in the window.
function automatic logic bg_far(input logic [19:0] x);
    bg_far = !((&x) || !(|x));
endfunction
wire bg_jcc = (opcode[7:4] == 4'h7) || (njcc_row && njcc_pair);
wire bg_jmp = (opcode == 8'hEB) || (opcode == 8'hE9);
// P2i Lab (loop2, the Fast core, 2026-12-30): LOOP too (loop1: it is a relative branch whose condition is its count register, and its counter learns as a Jcc's does). Guessed, it issues with the
// register's answer turned round: its own step jumps, to the address behind it, when the loop ENDS (hardwired_control.sv branch_ustep_go_r). 3DBench's loops: a clock less each time round.
// +p2i_loop2_off (simulation): never guessed, two clocks; +p2i_loop2_break (simulation only, a broken version for it): the answer is not turned round.
logic loop2_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_loop2_off")) loop2_off_sim = 1'b1;
// synthesis translate_on
wire bg_lop = (opcode == 8'hE2) && !fast_off && !loop1_off_sim && !loop2_off_sim;
assign d1_bg  = (bg_jmp || ((bg_jcc || bg_lop) && d1_bjh_str && !bjh_off_sim)) && !prefix_0f && (prefix_count == 4'd0) && !bg_off && handoff_raw_valid;
assign d1_bgd = brd_one ? {{6{k1q[15]}}, k1q[15:8]} : brd_two ? k1q[29:16] : k1q[21:8];
assign d1_bgf = !brd_one && (brd_two ? bg_far(data32 ? k1q[47:28] : {{16{k1q[31]}}, k1q[31:28]})
                                     : bg_far(data32 ? k1q[39:20] : {{16{k1q[23]}}, k1q[23:20]}));
assign d1_bgl = brd_one ? 3'd2 : (brd_two ? 3'd4 : 3'd3) + {1'b0, data32, 1'b0};
reg    skel_bg_r;
always_ff @(posedge clk) skel_bg_r <= reset_n && !q_flush && (d1_handoff ? d1_bg : skel_bg_r);
assign d2_bg  = skel_bg_r;
assign skel_bjh = skel_bjh_r;
assign skel_bjh_nt = skel_bjh_nt_r;
`else
wire d1_jcc_back = 1'b0;
wire skel_jcc_back_r = 1'b0;
assign d1_bg = 1'b0, d1_bgd = 14'd0, d1_bgf = 1'b0, d1_bgl = 3'd0, d2_bg = 1'b0;
`endif

// P2i Lab: no literal-fit test (lit2_kind == LIT_NONE || lit1_size + lit2_size <= 4) in the
// D1 term. entry_jmp_call(d1_issue_entry) is 1 only for E8, E9 and EB without 0F
// (build_struct_work), which pla_control_opcode_lookup gives no ModR/M and one literal (E8/E9
// one immediate of 2 or 4 bytes, EB one disp8), so the test was 1 whenever this term could be.
// It put the whole literal-size decode on halt_speculative -> pf_can_fetch -> pf_linear_addr.
// Checked in simulation below ("P2I JMPCALL MISMATCH"). A Jcc has one literal of 1, 2 or 4
// bytes, so the test was 1 for it too (bjcc).
assign decq_has_jmp_call =
    (d2_push && (entry_jmp_call(push_entry) || skel_jcc_back_r)) ||
    // D1 holds a decoded instruction until D2 takes it.
    (d1_preread_handoff && (k1q_avail >= {1'b0, handoff_adv}) &&
     (entry_jmp_call(d1_issue_entry) || d1_jcc_back));

// synthesis translate_off
// P2i Lab: check of decq_has_jmp_call without the literal-fit test ("P2I JMPCALL MISMATCH"),
// every clock edge with reset_n high. All terms are combinational on the current values, so
// testbench writes and registers not yet loaded cannot upset it ((a) skips an X, 4-state only):
// (a) the old expression, with handoff_one_d2 as it was, equals decq_has_jmp_call;
// (b) the invariant the change rests on: a D1 JMP/CALL rel passes the literal-fit test;
// (c) the table facts behind (b): a D1 JMP/CALL rel has no ModR/M, no SIB, no second literal.
//     In 16-bit code without 66/67 the fit test is 1 for every instruction (at most 4 literal
//     bytes), so only (c) can see a JMP/CALL that gained a ModR/M or a second literal there.
wire p2i_jmpcall_fit = (handoff_work.lit2_kind == LIT_NONE) ||
                       (handoff_lit_size <= 4'd4);
wire p2i_jmpcall_one_d2 = p2i_jmpcall_fit && (k1q_avail >= {1'b0, handoff_adv});
wire p2i_jmpcall_old = (d2_push && (entry_jmp_call(push_entry) || skel_jcc_back_r)) ||
                       (d1_preread_handoff && p2i_jmpcall_one_d2 &&
                        (entry_jmp_call(d1_issue_entry) || d1_jcc_back));
wire p2i_jmpcall_d1 = entry_jmp_call(d1_issue_entry);
// P2I BJCC (bjcc): the D2 halt term is set only for a Jcc whose captured displacement is
// negative (rel8 is sign-extended, rel16 / rel32 are mirrored from the immediate: the sign is
// bit 15 in 16-bit code, bit 31 in 32-bit code). A backward Jcc it missed would only be slower.
wire p2i_bjcc_disp_neg = skel.entry.data32 ? push_entry.displacement[31] : push_entry.displacement[15];
always @(posedge clk) begin
    if (reset_n && d2_push && skel_jcc_back_r &&
        ((push_entry.rel_branch_kind != REL_BRANCH_JCC) || !p2i_bjcc_disp_neg))
        $fatal(1, "P2I BJCC: fetch halted for a D2 instruction that is not a backward Jcc: kind %0d disp %08x data32 %b",
               push_entry.rel_branch_kind, push_entry.displacement, skel.entry.data32);
end
always @(posedge clk) begin
    if (reset_n) begin
        if ((^{decq_has_jmp_call, p2i_jmpcall_old} !== 1'bx) &&
            (decq_has_jmp_call !== p2i_jmpcall_old))
            $fatal(1, "P2I JMPCALL MISMATCH: new %b old %b op %02x 0f %b avail %0d adv %0d d2_push %b d1 %b",
                   decq_has_jmp_call, p2i_jmpcall_old, opcode, prefix_0f, k1q_avail,
                   handoff_adv, d2_push, d1_preread_handoff);
        if (p2i_jmpcall_d1 && !p2i_jmpcall_fit)
            $fatal(1, "P2I JMPCALL MISMATCH: JMP/CALL rel fails the literal-fit test: op %02x 0f %b lit1 %0d lit2 kind %0d size %0d",
                   opcode, prefix_0f, handoff_work.lit1_size, handoff_work.lit2_kind,
                   handoff_work.lit2_size);
        if (p2i_jmpcall_d1 &&
            ((handoff_work.lit2_kind != LIT_NONE) || handoff_work.entry.has_modrm ||
             struct_work.need_sib))
            $fatal(1, "P2I JMPCALL MISMATCH: JMP/CALL rel with a ModR/M or a second literal: op %02x 0f %b modrm %b sib %b lit2 kind %0d",
                   opcode, prefix_0f, handoff_work.entry.has_modrm, struct_work.need_sib,
                   handoff_work.lit2_kind);
    end
end
// synthesis translate_on

//=============================================================================
// Structural Decode
//=============================================================================

task automatic build_struct_work(
    input logic [53+RECIPE_ID_BITS:0] sensitivity_inputs,
    output decoder_work_t w,
    output logic [2:0]    s_len,
    output logic          oth_go,            // P2i Lab (entals): another routine than the tables' one,
    output logic [11:0]   oth_ep             // ...which
);
    logic [11:0] ctl_bits;
    logic [ENTRY_SLOT_BITS-1:0] entry_first;
    logic [ENTRY_SLOT_BITS-1:0] entry_final;
    recipe_rom_t rom_recipe;
    logic [6:0]  group_dec;
    logic        entry_group;
    logic        has_modrm;
    logic        has_sib;
    logic [2:0]  disp_size;
    logic [2:0]  imm_total_size;
    logic [2:0]  imm_first_size;
    logic        imm_sign_extend;
    logic        invalid_lock;
    logic        instr_bswap;
    logic        instr_pusha, instr_popa;    // P2i Lab: entered at their unrolled routines
    logic        instr_popsr_rm;             // P2i Lab: POP ES / POP DS in real mode, no mode jump
    logic        instr_lxs_rm;               // P2i Lab: LDS / LES m in real / V86 mode, no mode jump
    logic        instr_sh1w;                 // P2i Lab (sh1c): a register shift by imm8 / 1 on one word
    logic        instr_shl1;                 // P2i Lab (shl1): SHL / RCL of a register by 1 as ADD / ADC r,r
    logic [11:0] entry_rm;                   // P2i Lab: the entry of any of them, from the opcode bits
    logic        instr_xadd;
    logic        instr_cmpxchg;
    logic        instr_invd;
    logic        instr_p5;                   // P2i Lab (p5): one of the Pentium's instructions, and its entry
    logic [11:0] entry_p5;
    logic [11:0] entry_486;
    logic        instr_fmul;                 // P2i Lab (fmul): IMUL / MUL at the fast routines
    logic [11:0] entry_fmul;                 // P2i Lab (fmul): their entry, from opcode and mod
    logic        instr_loop1;                // P2i Lab (loop1): LOOP at B5B, JCXZ at B5D
    logic        instr_flg1;                  // P2i Lab (flg1)
    logic        instr_escud;                // P2i Lab (escud): an ESC opcode that is no instruction
    logic        is_setcc;
    logic        is_movzx_movsx;
    logic        is_movzx_word;
    logic        is_xlat;
    logic        is_byte_operand;
    logic [3:0]  len_opc;
    logic [2:0]  len_disp;
    begin
        w = '0;
        s_len = 3'd1;
        ctl_bits = pla_control_opcode_lookup(prefix_0f, opcode);

        // P2i Lab (njcc): the pair 0F 8x is kept as its second byte with has_0f
        w.entry.opcode = njcc_row ? modrm : opcode;
        w.entry.has_0f = prefix_0f || njcc_row;
        w.entry.has_rep = prefix_rep;
        w.entry.prefix_count = prefix_count;
        w.entry.data32 = data32;
        w.entry.addr32 = addr32;
        w.entry.rep_lock = prefix_rep_lock;
        w.entry.seg = prefix_seg;
        w.entry.has_d_bit = ctl_bits[11] & ~ctl_bits[10] & ctl_bits[9] &
                             ctl_bits[8] & ctl_bits[2] & ctl_bits[1];
        w.entry.has_embedded_register = ~ctl_bits[2];
        w.entry.has_w_bit = ctl_bits[1];
        w.entry.is_pushpop_seg = ctl_bits[3];
        w.entry.update_flags = ctl_bits[4];

        has_modrm = d1_hm;                                                                      // (hasmod: ctl_bits[2] & ~ctl_bits[0])
        imm_sign_extend = 1'b0;
        imm_total_size = 3'd0;
        imm_first_size = 3'd0;

        // A PE/D change flushes the frontend, so a skeleton is never consumed
        // across a mode switch.
        entry_first = entry_rom_sel;
        // Decode group validity and row in parallel with entry_first. This
        // keeps the group select off the first-level entry PLA result.
        group_dec = pla_group_lookup({data32, opcode, pe_enable, prefix_0f});
        entry_group = group_dec[6] && has_modrm;
        entry_final = entry_group ? group_rom_sel : entry_first;
        // P2i Lab: LOCK is tested on its own bit: a REP / REPNE after it took the shared field
        // (LOCK REPE CMPSB ran where a CPU raises #UD)
        invalid_lock = check_lock_invalid(prefix_lock ? PREFIX_LOCK : PREFIX_NOREPLOCK,
                                          prefix_0f, opcode, has_modrm, modrm);
        instr_bswap = prefix_0f && (opcode[7:3] == 5'b11001);
        // Other 486 additions with optimizer-owned entries.
        instr_xadd = prefix_0f && (opcode[7:1] == 7'b1100000);
        instr_cmpxchg = prefix_0f && (opcode[7:1] == 7'b1011000);
        instr_invd = prefix_0f && (opcode[7:1] == 7'b0000100);
`ifdef P2I_CORE_FAST
        instr_p5 = 1'b1;
        entry_p5 = UADDR_P5_CPUID;
        case ({prefix_0f, opcode})
            9'h1A2: ;
            9'h130: entry_p5 = UADDR_P5_WRMSR;
            9'h131: entry_p5 = UADDR_P5_RDTSC;
            9'h132: entry_p5 = UADDR_P5_RDMSR;
            9'h1C7: begin entry_p5 = UADDR_P5_CX8;  instr_p5 = (modrm[7:6] != 2'b11) && (modrm[5:3] == 3'd1); end
            9'h120: begin entry_p5 = UADDR_P5_RCR4; instr_p5 = (modrm[5:3] == 3'd4); end
            9'h122: begin entry_p5 = UADDR_P5_WCR4; instr_p5 = (modrm[5:3] == 3'd4); end
            default: instr_p5 = 1'b0;
        endcase
        if (p5_off_sim) instr_p5 = 1'b0;
`else
        instr_p5 = 1'b0;
        entry_p5 = 12'd0;
`endif
        instr_pusha = !prefix_0f && (opcode == 8'h60) && !fast_off && !pusha_off_sim;
        instr_popa = !prefix_0f && (opcode == 8'h61) && !fast_off && !pusha_off_sim;
        instr_popsr_rm = !prefix_0f && ((opcode == 8'h07) || (opcode == 8'h1F) ||
                                        (opcode == 8'h17)) &&
                         !pe_enable && !fast_off && !popsr_off_sim;
        // P2i Lab: LDS / LES with a memory operand in real and V86 mode (pe_enable is
        // CR0.PE && !EFLAGS.VM) enter copies of 0BB-0C1 / 0C2-0C8 without the word that carried
        // the jump to the protected-mode routine (never taken there): one cycle less. The
        // register form keeps the group ROM's #UD entry (82B), LOCK the invalid-LOCK entry.
        instr_lxs_rm = !prefix_0f && ((opcode == 8'hC4) || (opcode == 8'hC5)) &&
                       (modrm[7:6] != 2'b11) && !pe_enable && !fast_off && !lxs_off_sim;
`ifdef P2I_CORE_FAST
        // P2i Lab (shl1, the Fast core, 2026-12-29): SHL r,1 IS ADD r,r, RCL r,1 IS ADC r,r. As shifts they made their result a clock
        // later than an addition does (SHL: the next instruction that reads it lost a clock) or in two words (RCL, which no recipe
        // had: three clocks). They enter at the register ALU's word 01D with the register as both operands and the recipe of ADD or ADC:
        // a clock each, the result there for the next instruction, RCL's carry from the forwarded flags. An addition of a register to
        // itself has the carry and the overflow of a shift by one bit; the rest is set right in data_unit.sv (AF stays, RCL leaves
        // SF, ZF and PF alone). D0 / D1 /4 and /2 with a register, no REP or LOCK; /6 (SAL's double), RCR, the memory forms, the
        // other cores, the fast-off switch and +p2i_shl1_off keep their words. Checks "P2I SHL1" (z486.sv, data_unit.sv).
        instr_shl1 = !prefix_0f && (opcode[7:1] == 7'b1101000) && (modrm[7:6] == 2'b11) &&
                     ((modrm[5:3] == 3'd4) || (modrm[5:3] == 3'd2)) && (prefix_rep_lock == PREFIX_NOREPLOCK) &&
                     !fast_off && !shl1_off_sim;
        // P2i Lab (sh1c, the Fast core, 2026-12-05): ROL / ROR / SHL / SHR / SAR of a register by
        // an immediate (C0 / C1) or by 1 (D0 / D1) enter at their SHIFT2 word (0FA / 106) as a
        // one-uStep recipe, their SHIFT1 state loaded at the issue (shifter.sv sh1c_load): one
        // word, and the successor may take the dead slot (B1). RCL / RCR / SAL (/2 /3 /6: no
        // hardwired recipe at 0F9 / 105), the memory forms, REP / LOCK, the other cores, the
        // fast-off switch and +p2i_sh1c_off keep the two words.
        instr_sh1w = !prefix_0f && (opcode[7:5] == 3'b110) && (opcode[3:1] == 3'b000) &&
                     (modrm[7:6] == 2'b11) && (modrm[5:3] != 3'd2) && (modrm[5:3] != 3'd3) &&
                     (modrm[5:3] != 3'd6) && (prefix_rep_lock == PREFIX_NOREPLOCK) &&
                     !fast_off && !sh1c_off_sim && !instr_shl1;
`else
        instr_shl1 = 1'b0;
        instr_sh1w = 1'b0;
`endif
        // The real-mode overrides and the one-word shifts as one select beside entry_final (one
        // mux level on the group ROM path), the entry from the opcode alone: 07 / 17 / 1F have bit
        // 7 clear; C4 / C5 bits 7 and 2 set; C0 / C1 / D0 / D1 bit 7 set and bit 2 clear, bit 4
        // picking 106 (by 1) over 0FA (by an immediate).
`ifdef P2I_CORE_FAST
        entry_rm = (opcode[7] && !opcode[2]) ? (opcode[4] ? 12'h106 : 12'h0FA) :
                   opcode[7] ? (opcode[0] ? UADDR_LDS_RM : UADDR_LES_RM)
                             : ((opcode[4:3] == 2'b10) ? UADDR_POPSS_RM : UADDR_POPSR_RM);
`else
        entry_rm = opcode[7] ? (opcode[0] ? UADDR_LDS_RM : UADDR_LES_RM)
                             : ((opcode[4:3] == 2'b10) ? UADDR_POPSS_RM : UADDR_POPSR_RM);
`endif
        entry_486 = instr_bswap ? UADDR_BSWAP :
                    instr_xadd ? ((modrm[7:6] == 2'b11) ? UADDR_XADD_R : UADDR_XADD_M) :
                    instr_cmpxchg ? ((modrm[7:6] == 2'b11) ? UADDR_CMPXCHG_R
                                                           : UADDR_CMPXCHG_M) :
                    UADDR_INVD;
`ifdef P2I_CORE_FAST
        // P2i Lab (fmul, the Fast core, 2026-12-05): IMUL r,r/m (0F AF), IMUL r,r/m,imm (69 / 6B)
        // and MUL / IMUL r/m (F6 / F7 /4 /5) enter the fast routines (B10-B29, ucode_optimize.py):
        // the operands in MDTMP and TMPB by the first word (FMUL_LD), one DSP start (FMUL_GO), the
        // product and CF / OF taken from the partial sums, no repeat loop: 0F AF 8 / 10 -> 3 / 5
        // cycles, 69 / 6B 9 -> 3 / 5, F6 / F7 13 / 15 -> 4 / 6 (register / memory). The entry
        // from the opcode and mod alone (69 / 6B have bit 7 clear, F6 / F7 set). LOCK keeps the
        // invalid-LOCK entry (first in the select below); the other cores, the fast-off switch
        // and +p2i_fmul_off keep the 386's routines.
        instr_fmul = !fast_off && !fmul_off_sim &&
                     ((prefix_0f && (opcode == 8'hAF)) ||
                      (!prefix_0f && ((opcode == 8'h69) || (opcode == 8'h6B))) ||
                      (!prefix_0f && (opcode[7:1] == 7'b1111011) && (modrm[5:4] == 2'b10)));
        entry_fmul = prefix_0f ? ((modrm[7:6] == 2'b11) ? UADDR_FMUL_RR : UADDR_FMUL_RM) :
                     !opcode[7] ? ((modrm[7:6] == 2'b11) ? UADDR_FMUL_IMM_R : UADDR_FMUL_IMM_M) :
                     ((modrm[7:6] == 2'b11) ? UADDR_FMUL_MD_R : UADDR_FMUL_MD_M);
`else
        instr_fmul = 1'b0;
        entry_fmul = 12'h000;
`endif
`ifdef P2I_CORE_FAST
        // (x87rf1, m64x, st4, sw3, st8, wait1: the aliased routines, found outside this task: entals)
        // P2i Lab (loop1, the Fast core, 2026-12-16): LOOP (E2, the routine 057, eight clocks taken) and JCXZ / JECXZ (E3, the
        // routine 051) as a hardwired relative branch like a Jcc, one clock not taken and three taken. Its condition is the
        // count register alone, read in D2 with the interlocks of an address register (handoff_d2 below; z486.sv loop_go);
        // LOOP's only word (B5B) writes the count less one, no flag. Only where the operand size and the address size agree
        // (the count register has the second, the new EIP the first); a REP or LOCK prefix, LOOPE / LOOPNE, the other cores,
        // the fast-off switch and +p2i_loop1_off keep the routines.
        instr_loop1 = !prefix_0f && (opcode[7:1] == 7'b1110001) && (data32 == addr32) &&
                      (prefix_rep_lock == PREFIX_NOREPLOCK) && !prefix_lock && !fast_off && !loop1_off_sim;
        // P2i Lab (flg1, the Fast core, 2026-12-30): CLC, STC and CMC (F8, F9, F5; the routine 7EF, three clocks) as a hardwired recipe of one word, as NOP is: FLGOPS writes the carry at the
        // end of its clock, behind the flags of the instruction before it that reach EFLAGS at the same edge. For the interlocks it reads the flags as an ADC does (it follows an ALU
        // instruction or a shift at once, CMC takes the forwarded carry; behind an ALU instruction with a memory operand it waits for the load's flags) and writes them.
        instr_flg1 = !prefix_0f && ((opcode == 8'hF5) || (opcode[7:1] == 7'b1111100)) &&
                     (prefix_rep_lock == PREFIX_NOREPLOCK) && !prefix_lock && !fast_off && !flg1_off_sim;
`else
        instr_loop1 = 1'b0;
        instr_flg1 = 1'b0;
`endif
        w.entry.boundary_action = invalid_lock ? BOUNDARY_ACTION_NONE :
            decode_boundary_action(prefix_0f, opcode, has_modrm, modrm);
        w.entry.seg_reg_sel = decode_segment_register(prefix_0f, opcode,
                                                       has_modrm, modrm);
        w.entry.cmptest_is_cmp = (opcode[7:2] == 6'b100000) ||
                                 (opcode[7:3] == 5'b00111) || instr_cmpxchg;
        w.entry.decoded_alu_op = (instr_xadd || (instr_shl1 && modrm[5])) ? ALU_ADD :      // (shl1: RCL's /2 is ADC's number already)
                                 decode_instruction_alu_op(prefix_0f, opcode,
                                                           has_modrm, modrm);
        w.entry.mul_signed = (!prefix_0f &&
                              (opcode == 8'h69 || opcode == 8'h6B)) ||
                             (prefix_0f && opcode == 8'hAF) ||
                             (!prefix_0f && has_modrm &&
                              (opcode == 8'hF6 || opcode == 8'hF7) &&
                              modrm[5:3] == 3'd5);
        w.entry.div_quotient_zf = !prefix_0f && has_modrm &&
                                  (opcode == 8'hF6 || opcode == 8'hF7) &&
                                  modrm[5:3] == 3'd6;
        w.entry.flag_op = decode_flag_op(prefix_0f, opcode);
        if (!prefix_0f && opcode[7:3] == 5'b11011)
            w.entry.fop = {opcode[2:0], modrm};
        w.entry.shift_is_double = prefix_0f &&
            ((opcode == 8'hA4) || (opcode == 8'hA5) ||
             (opcode == 8'hAC) || (opcode == 8'hAD));
        w.entry.shift_right = opcode[3];
        w.entry.shift_operation = modrm[5:3];
        w.entry.port_io = !prefix_0f &&
            ((opcode[7:2] == 6'b011011) ||  // 6C-6F: INS/OUTS
             (opcode[7:2] == 6'b111001) ||  // E4-E7: IN/OUT imm8
             (opcode[7:2] == 6'b111011));   // EC-EF: IN/OUT DX
        // P2i Lab: decq_has_jmp_call's D1 test relies on JMP/CALL rel being E8, E9 and EB
        // without 0F, which pla_control_opcode_lookup gives no ModR/M and one literal. A change
        // here or in those PLA rows must keep that (checked in simulation, "P2I JMPCALL").
        if ((!prefix_0f && (opcode[7:4] == 4'h7)) || njcc_row ||
            ( prefix_0f && (opcode[7:4] == 4'h8)))
            w.entry.rel_branch_kind = REL_BRANCH_JCC;
        else if (!prefix_0f && ((opcode == 8'hEB) || (opcode == 8'hE9)))
            w.entry.rel_branch_kind = REL_BRANCH_JMP;
        else if (!prefix_0f && (opcode == 8'hE8))
            w.entry.rel_branch_kind = REL_BRANCH_CALL;
        else if (instr_loop1)                        // P2i Lab (loop1)
            w.entry.rel_branch_kind = REL_BRANCH_JCC;
        // P2i Lab (lockbr, 2026-12-16): LOCK before a relative branch is #UD, and its entry (the #UD
        // routine, above) is no branch: with the kind kept, D2 asked for the branch's target line,
        // and the flush to the #UD handler, taken for the branch's own, ran the bytes of that line;
        // a LOCK CALL rel also went to its target first. +p2i_lockbr_off (simulation, broken on
        // purpose): the kind kept.
        if (prefix_lock && !lockbr_off_sim)
            w.entry.rel_branch_kind = REL_BRANCH_NONE;
        w.entry.branch_rel8 = (!prefix_0f &&
                               ((opcode[7:4] == 4'h7) || (opcode == 8'hEB))) || instr_loop1;
        // CMPXCHG's JNcond takes its mismatch path when ZF is clear.
`ifdef P2I_CORE_FAST
        w.entry.branch_condition = instr_cmpxchg ? 4'h4 :
                                   njcc_row ? {modrm[3:1], modrm[0] || njcc_brk1_sim} :
                                   opcode[3:0];
`else
        w.entry.branch_condition = instr_cmpxchg ? 4'h4 : opcode[3:0];
`endif
        if (!prefix_0f && (opcode[7:1] == 7'b1110000))
            w.entry.repeat_kind = opcode[0] ? REPEAT_KIND_LOOPE
                                             : REPEAT_KIND_LOOPNE;
        // P2i Lab: PUSHA and POPA keep their stack flags and take another routine.
        // P2i Lab (entals): the tables' routine here; the one that takes its place goes beside it, chosen outside this task
        w.entry.entry_point = entry_final[11:0];
        // P2i Lab (escud): an undefined ESC opcode makes the x87's #NM test, then raises #UD. No recipe, no overlay: no command goes to
        // the FPU, whose pointers and pending error stay as they are (a pending error does not come first).
        instr_escud = !prefix_0f && (opcode[7:3] == 5'b11011) && esc_undefined(opcode[2:0], modrm) && !escud_off_sim;
        oth_go = invalid_lock || instr_p5 || instr_bswap || instr_xadd || instr_cmpxchg || instr_invd ||
                 instr_pusha || instr_popa || instr_popsr_rm || instr_lxs_rm || instr_sh1w || instr_shl1 || instr_fmul || instr_loop1 || instr_flg1 || instr_escud;
        oth_ep = invalid_lock ? UADDR_INVALID_LOCK :
                 instr_escud ? UADDR_ESC_UD :
                 instr_p5 ? entry_p5 :              // P2i Lab (p5): Fast core only
                 (instr_bswap || instr_xadd || instr_cmpxchg || instr_invd)
                     ? entry_486 :
                 instr_pusha ? UADDR_PUSHA486 :
                 instr_popa ? UADDR_POPA486 :
                 instr_shl1 ? 12'h01D :             // P2i Lab (shl1): Fast core only
                 (instr_popsr_rm || instr_lxs_rm || instr_sh1w) ? entry_rm :
                 instr_fmul ? entry_fmul :          // P2i Lab (fmul): Fast core only
                 instr_flg1 ? UADDR_FLG1 :          // P2i Lab (flg1): Fast core only
                 (opcode[0] ? UADDR_JCXZ1 : UADDR_LOOP1);   // P2i Lab (loop1): Fast core only
        w.entry.stack_op = (invalid_lock || instr_bswap || instr_xadd || instr_cmpxchg ||
                            instr_invd || instr_p5) ? 1'b0 : entry_final[13];
        w.entry.stack_dir = (invalid_lock || instr_bswap || instr_xadd || instr_cmpxchg ||
                             instr_invd || instr_p5) ? 1'b0 : entry_final[12];
        // The decode ROMs hold the effective (overlay-resolved) entry and its
        // recipe ID. A REP or LOCK prefix leaves no hardwired recipe; an
        // invalid LOCK's #UD entry has no early kind or entry action. ADC/SBB
        // read the carry flag (reads_carry); the operand-byte bit is the
        // opcode's.
        rom_recipe = recipe_id_decode(entry_final[ENTRY_SLOT_BITS-1:16]);
        w.entry.recipe = ((prefix_rep_lock == PREFIX_NOREPLOCK) && !instr_escud)
                       ? rom_recipe.meta : '0;
        w.entry.recipe.reads_flags = w.entry.recipe.reads_flags ||
            ((prefix_rep_lock == PREFIX_NOREPLOCK) && rom_recipe.reads_carry &&
             ((w.entry.decoded_alu_op == ALU_ADC) ||
              (w.entry.decoded_alu_op == ALU_SBB)));
        w.entry.recipe.op_byte = njcc_row ? !modrm[0] : recipe_op_byte(prefix_0f, opcode);
`ifdef P2I_CORE_FAST
        // P2i Lab (sh1c): a one-word shift keeps the recipe of 0F9 / 105 (entry_final's ROM slot)
        // as one uStep: its only word, 0FA / 106, is the recipe's RNI word.
        if (instr_sh1w)
            w.entry.recipe.multi_ustep = 1'b0;
        w.entry.sh1w = instr_sh1w;
        // P2i Lab (shl1): the recipe of ADD r,r (the group ROM's slot names the shift's, or none for RCL)
        if (instr_shl1) begin
            w.entry.recipe = '0;
            w.entry.recipe.hardwired = 1'b1;
            w.entry.recipe.commit_sel = RECIPE_COMMIT_ALU;
            w.entry.recipe.reads_dst = 1'b1;
            w.entry.recipe.reads_src = 1'b1;
            w.entry.recipe.writes_flags = 1'b1;
            w.entry.recipe.reads_flags = !modrm[5];
            w.entry.recipe.op_byte = !opcode[0];
        end
        w.entry.shl1 = instr_shl1;
        // P2i Lab (flg1): no register, the flags
        if (instr_flg1) begin
            w.entry.recipe = '0;
            w.entry.recipe.hardwired = 1'b1;
            w.entry.recipe.reads_flags = 1'b1;
            w.entry.recipe.writes_flags = 1'b1;
        end
        // P2i Lab (loop1): the decoder describes these two itself (the Jcc's recipe, sh1c_spec_recipe)
        if (instr_loop1) begin
            w.entry.recipe = '0;
            w.entry.recipe.hardwired = 1'b1;
            w.entry.recipe.commit_sel = opcode[0] ? RECIPE_COMMIT_NONE : RECIPE_COMMIT_ALU;
            w.entry.recipe.uses_ea = 1'b1;
            w.entry.recipe.reads_ecx = 1'b1;
            w.entry.recipe.jcc = 1'b1;
            w.entry.recipe.br_rel = 1'b1;
        end
        w.entry.loop1 = instr_loop1;
        // P2i Lab (rdf): a multiplication by memory: its operand is read at the issue
        if (instr_fmul && (modrm[7:6] != 2'b11))
            w.entry.recipe.uses_ea = (prefix_rep_lock == PREFIX_NOREPLOCK);
`endif
        w.entry.recipe_early = (invalid_lock || instr_escud) ? RECIPE_EARLY_SEQ :
                               instr_loop1 ? RECIPE_EARLY_BRANCH :                         // (P2i Lab, loop1)
                               (instr_shl1 || instr_flg1) ? RECIPE_EARLY_NONE :                       // (flg1)
                               (instr_fmul && (modrm[7:6] != 2'b11)) ? RECIPE_EARLY_RMW : rom_recipe.early;               // (rdf)
                                                                                  // (P2i Lab, shl1)
        w.entry.ucode_action = (invalid_lock || instr_escud || instr_shl1 || instr_flg1) ? RECIPE_ACTION_NONE :
                               (instr_fmul && (modrm[7:6] != 2'b11)) ? RECIPE_ACTION_RMW_FAST : rom_recipe.action;         // (rdf)
        // BSWAP has a fixed r32 operand even in a 16-bit code segment.
        if (instr_bswap)
            w.entry.data32 = 1'b1;

        // Resolve architectural widths once in D1. These exceptions are the
        // same ones that cannot be represented by the generic W-bit rule.
        is_setcc = prefix_0f && (opcode[7:4] == 4'b1001);
        is_movzx_movsx = prefix_0f && (opcode[7:4] == 4'b1011) &&
                          (opcode[2:1] == 2'b11);
        is_movzx_word = is_movzx_movsx && opcode[0];
        is_xlat = !prefix_0f && (opcode == 8'hD7);
        is_byte_operand = is_setcc ? 1'b1 :
                          is_movzx_movsx ? 1'b0 :
                          is_xlat ? 1'b1 :
                          (w.entry.has_embedded_register && w.entry.has_w_bit)
                              ? ~opcode[3] :
                          w.entry.has_w_bit ? ~opcode[0] : 1'b0;
        w.entry.operand_size = is_byte_operand ? 2'd0 :
                               is_movzx_word ? 2'd2 :
                               w.entry.data32 ? 2'd2 : 2'd1;
        w.entry.source_size = is_movzx_movsx
                            ? (opcode[0] ? 2'd1 : 2'd0)
                            : w.entry.operand_size;

        // P2i Lab (crmod): len_opc[3] is has_modrm but for 0F 20-26
        len_opc = {k1p_lp[0] || k1p_lp[12], k1p_pre_ha};                                        // (len2g: d1_length_lookup(...) | crmod_was)
        has_sib = len_opc[3] && addr32 && (modrm[7:6] != 2'b11) && (modrm[2:0] == 3'b100);
        disp_size = (len_opc[3] && !has_sib) ? modrm_disp_size(addr32, modrm, 8'h00, 1'b0) : 3'd0;
        w.entry.has_sib = has_sib;
        w.need_sib = has_sib;
        if (has_modrm) begin
            s_len = 3'd2;

            unique case (ctl_bits[11:10])
                2'b00: imm_total_size = 3'd1;
                2'b01: imm_total_size = data32 ? 3'd4 : 3'd2;
                2'b10: imm_total_size = 3'd0;
                default: begin
                    imm_total_size = 3'd1;
                    imm_sign_extend = 1'b1;
                end
            endcase

            if ((opcode[7:1] == 7'b1111011) && (modrm[5:3] >= 3'd2))
                imm_total_size = 3'd0;

            w.entry.has_modrm = 1'b1;
            w.entry.modrm = modrm;
            // MOV CR/DR/TR (0F 20-26) has no immediate: its microcode reads the
            // register number from IMM (SELECT_DR_TR: (IMM >> 3) & 7), which
            // the 386 loads with the ModRM byte.
            if (prefix_0f && opcode[7:3] == 5'b00100)
                w.entry.immediate = {24'h0, modrm};
            w.entry.sib = 8'h00;
            w.entry.imm_size = imm_total_size;
            w.pending_imm_size = has_sib ? imm_total_size : 3'd0;
            w.pending_imm_sign_extend = has_sib ? imm_sign_extend : 1'b0;
            select_register_fields(prefix_0f, opcode, 1'b1, modrm,
                                   w.entry.src_reg_sel, w.entry.dst_reg_sel);

            if (!has_sib) begin
                if (disp_size != 3'd0) begin
                    w.lit1_kind = LIT_DISP;
                    w.lit1_size = disp_size;
                    // Normalize disp8 while D2 captures the literal so the
                    // live EA path consumes one ready 32-bit addend.
                    w.lit1_sign_extend = (disp_size == 3'd1);
                end
                if (imm_total_size != 3'd0) begin
                    if (w.lit1_kind == LIT_NONE) begin
                        w.lit1_kind = LIT_IMM;
                        w.lit1_size = imm_total_size;
                        w.lit1_sign_extend = imm_sign_extend;
                    end else begin
                        w.lit2_kind = LIT_IMM;
                        w.lit2_size = imm_total_size;
                        w.lit2_sign_extend = imm_sign_extend;
                    end
                end
            end
        end else begin
            if (njcc_row) s_len = 3'd2;             // P2i Lab (njcc): both opcode bytes
            select_register_fields(prefix_0f, opcode, 1'b0, 8'h00,
                                   w.entry.src_reg_sel, w.entry.dst_reg_sel);
            if (instr_loop1) w.entry.dst_reg_sel = 3'd1;           // P2i Lab (loop1): its word's DSTREG is (E)CX

            if (!prefix_0f && opcode[7:2] == 6'b101000) begin
                // MOV AL/eAX,moffs and MOV moffs,AL/eAX.
                w.entry.has_moffs = 1'b1;
                imm_total_size = addr32 ? 3'd4 : 3'd2;
                imm_first_size = imm_total_size;
            end else begin
                unique case (ctl_bits[11:6])
                    6'b100111: imm_total_size = 3'd1;
                    6'b110111: imm_total_size = data32 ? 3'd4 : 3'd2;
                    6'b000111: begin
                        imm_total_size = 3'd1;
                        imm_sign_extend = 1'b1;
                    end
                    6'b010111: imm_total_size = 3'd2;
                    6'b011111: imm_total_size = data32 ? 3'd4 : 3'd2;
                    6'b100010: begin
                        imm_total_size = 3'd1;
                        imm_sign_extend = 1'b1;
                    end
                    6'b101111: imm_total_size = 3'd3;
                    6'b111111: imm_total_size = data32 ? 3'd6 : 3'd4;
                    default:   imm_total_size = 3'd0;
                endcase

                imm_first_size = imm_total_size;
                unique case (ctl_bits[11:6])
                    6'b100010: imm_first_size = 3'd0;
                    6'b101111: imm_first_size = 3'd2;
                    6'b111111: imm_first_size = data32 ? 3'd4 : 3'd2;
                    default: ;
                endcase
            end

            w.entry.imm_size = imm_total_size;
            if (imm_total_size != 3'd0) begin
                if (imm_first_size != 3'd0) begin
                    w.lit1_kind = LIT_IMM;
                    w.lit1_size = imm_first_size;
                    w.lit1_sign_extend = imm_sign_extend && (imm_first_size == 3'd1);
                    w.lit1_mirror_disp = 1'b1;
                end
                if (imm_total_size != imm_first_size) begin
                    if (w.lit1_kind == LIT_NONE) begin
                        w.lit1_kind = LIT_DISP;
                        w.lit1_size = imm_total_size - imm_first_size;
                        w.lit1_sign_extend = imm_sign_extend;
                    end else begin
                        w.lit2_kind = LIT_DISP;
                        w.lit2_size = imm_total_size - imm_first_size;
                        w.lit2_sign_extend = imm_sign_extend;
                    end
                end
            end
        end

        // The cursor advance is on the K1Q loop: take the opcode-side length
        // from one flat table and the displacement from the raw ModR/M bits,
        // in parallel, then add once. entry.length keeps the serial terms;
        // the handoff check ties the two in simulation.
        len_disp = (addr32 && (modrm[7:6] != 2'b11) && (modrm[2:0] == 3'b100))
                 ? 3'd0 : modrm_disp_size(addr32, modrm, 8'h00, 1'b0);
        w.body_len = {2'b00, len_opc[2:0]} +
                     (len_opc[3] ? {2'b00, len_disp} : 5'd0);
        // The D1 cursor advance: opcode side plus ModR/M side (SIB byte and
        // displacement), two parallel table lookups and one add.
        w.adv_len = {2'b00, len_opc[2:0]} +
                    (len_opc[3] ? {2'b00, k1p_lp[11:9]}                                         // (len2g: d1_modrm_length_lookup)
                                : 5'd0);
        w.entry.length = {1'b0, prefix_count} + (prefix_0f ? 5'd1 : 5'd0) +
                         {2'b00, s_len} + {2'b00, disp_size} +
                         {2'b00, imm_total_size};
        w.entry.ind_is_ea = w.entry.has_modrm || w.entry.stack_op ||
                            w.entry.has_moffs;
    end
endtask

// synthesis translate_off
// Check the generated contents and speculative-cursor alignment anywhere D1
// is live. The X guard excludes only the startup preread.
// P2i Lab (njcc): the row of a 0F byte without prefix_0f is the near Jccs' (0F 80).
wire        njcc_row_now = !prefix_0f && (opcode == 8'h0f);
wire [15:0] pla_entry_now =
    pla_entry_lookup({data32, njcc_row_now ? 8'h80 : opcode, prefix_rep, pe_enable, 1'b1,
                      prefix_0f || njcc_row_now});
`ifdef P2I_CORE_FAST
longint njcc_n = 0, njcc_two = 0;
always @(posedge clk)
    if (reset_n && !q_flush && d1_handoff && (d1_issue_entry.rel_branch_kind == REL_BRANCH_JCC)) begin
        if (njcc_row) njcc_n <= njcc_n + 1;
        if (prefix_0f) njcc_two <= njcc_two + 1;
        if (njcc_row && ((modrm[7:4] != 4'h8) || (k1q_avail < 6'd2) || fast_off || njcc_off_sim))
            $fatal(1, "P2I NJCC: a pair handed off with second byte %02x, %0d bytes in view", modrm, k1q_avail);
    end
final if (njcc_n + njcc_two != 0)
    $display("[z486] njcc coverage: %0d near Jccs decoded in one clock, %0d with their 0F on its own", njcc_n, njcc_two);
`endif
// The preread group entry is the direct lookup of the D1 window.
reg [4*ENTRY_SLOT_BITS-1:0] group_rom_ref [0:1023];
initial $readmemh("pla_group_entry.hex", group_rom_ref);
wire [6:0]  group_row_now = pla_group_lookup({1'b0, opcode, 1'b1, prefix_0f});
wire [6:0]  group_dec_now = pla_group_lookup({data32, opcode, pe_enable, prefix_0f});
wire [11:0] group_ctl_now = pla_control_opcode_lookup(prefix_0f, opcode);
longint p2i_grprow_n = 0;                                                                                             // P2i Lab (grprow)
bit [1023:0] p2i_grprow_seen = '0;
always_ff @(posedge clk)
    if (reset_n && d1_handoff && group_dec_now[6] && group_ctl_now[2] && !group_ctl_now[0]) begin
        p2i_grprow_n <= p2i_grprow_n + 1;
        p2i_grprow_seen[group_row_lookup({prefix_0f, opcode}, {modrm[5:3], (modrm[7:6] != 2'b11)})] <= 1'b1;
    end
final $display("[decoder] grprow coverage: %0d second-level entries used, of %0d different rows", p2i_grprow_n, $countones(p2i_grprow_seen));
wire [4*ENTRY_SLOT_BITS-1:0] group_ref_word =
    group_rom_ref[{group_row_now[5:0], modrm[5:3], (modrm[7:6] != 2'b11)}];
// (len15: right behind 15 prefix bytes the row read is not the one of the 0F flag; the instruction raises #GP(0) at its first word, whatever its entry is)
always_ff @(posedge clk) begin
    if (reset_n && (k1q_avail >= 6'd2) && !q_flush && !consume_prefix && group_dec_now[6] && group_ctl_now[2] &&     // (d1stay: whenever the opcode and its ModR/M byte are in view)
        !group_ctl_now[0] && !p2i_pfx16 &&
        (group_rom_sel !==
         group_ref_word[{data32, pe_enable}*ENTRY_SLOT_BITS +: ENTRY_SLOT_BITS]))
        $fatal(1, "group ROM preread mismatch: op=%02x modrm=%02x 0f=%b rom=%06x ref=%06x",
               opcode, modrm, prefix_0f, group_rom_sel,
               group_ref_word[{data32, pe_enable}*ENTRY_SLOT_BITS +: ENTRY_SLOT_BITS]);
end

// The ROM holds the PLA entry, or its opcode-qualified overlay entry.
always_ff @(posedge clk) begin
    if (reset_n && !q_flush && !p2i_pfx16 && (k1q_avail != 6'd0) &&             // (len15: p2i_pfx16; romln: a byte in view)
        (^{entry_rom_sel, pla_entry_now} !== 1'bx) &&
        ((entry_rom_sel[15:12] !== pla_entry_now[15:12]) ||
         ((entry_rom_sel[11:0] !== pla_entry_now[11:0]) &&
          (entry_rom_sel[11:0] !==
           recipe_effective_entry(pla_entry_now[11:0], opcode, 8'h00)))))
        $fatal(1, "entry ROM mismatch: op=%02x rom=%04x pla=%04x",
               opcode, entry_rom_sel[15:0], pla_entry_now);
end
// synthesis translate_on

// Byte-operand recipes: the hazard checks address byte registers by
// {high, reg[1:0]}.
function automatic logic recipe_op_byte(input logic       has_0f_in,
                                        input logic [7:0] opcode_in);
    if (opcode_in[7:4] == 4'h4 || opcode_in[7:4] == 4'h5 || (has_0f_in && (opcode_in[7:4] == 4'hA)))   // P2i Lab (shxr, 2026-12-31): SHLD and SHRD by an immediate (0F A4, 0F AC) too
        recipe_op_byte = 1'b0;
    else if (opcode_in[7:4] == 4'hB && !has_0f_in)
        recipe_op_byte = !opcode_in[3];
    else
        recipe_op_byte = !opcode_in[0];
endfunction

// P2i Lab (cmpd): the register a direct CMP / TEST reads (none for the immediate forms). Its ROM
// recipe (0x02C / 0x035) reads the register in a later word, so the recipe names no GPR input; the
// direct token captures it at once, so the issue interlocks must know it, as an ALU load's
// destination (0x027's reads_dst). Always 0 outside the Fast core (vipt_cmpf is 0 there).
function automatic logic [7:0] cmpd_read_mask(input dec_entry_t e);
    logic [2:0] r;
    begin
        r = e.vipt_srcreg ? e.src_reg_sel : e.dst_reg_sel;
        cmpd_read_mask = 8'h00;
        if ((e.vipt_cmpf || e.vipt_st) && !e.vipt_imm)                    // (rmw1)
            cmpd_read_mask[e.recipe.op_byte ? {1'b0, r[1:0]} : r] = 1'b1;
    end
endfunction

// Architectural GPR inputs of a hardwired recipe, from its operand classes.
function automatic logic [7:0] recipe_read_mask(input dec_entry_t e);
    logic [7:0] mask;
    logic [2:0] dst_idx, src_idx;
    mask = e.stack_op ? 8'h10 : 8'h00;
    dst_idx = e.recipe.op_byte ? {1'b0, e.dst_reg_sel[1:0]} : e.dst_reg_sel;
    src_idx = e.recipe.op_byte ? {1'b0, e.src_reg_sel[1:0]} : e.src_reg_sel;
    if (e.recipe.reads_dst) mask[dst_idx] = 1'b1;
    if (e.recipe.reads_src) mask[src_idx] = 1'b1;
    if (e.recipe.reads_ecx) mask[3'd1] = 1'b1;
    recipe_read_mask = mask;
endfunction

function automatic decoder_work_t capture_sib(input decoder_work_t in,
                                              input logic [7:0]   sib_byte);
    decoder_work_t out;
    logic [2:0] disp_size;
    begin
        out = in;
        disp_size = modrm_disp_size(in.entry.addr32, in.entry.modrm,
                                    sib_byte, in.entry.has_sib);

        out.need_sib = 1'b0;
        out.entry.sib = sib_byte;
        out.entry.ea_uses_post_pop_esp = !in.entry.has_0f &&
            (in.entry.opcode == 8'h8F) && (sib_byte[2:0] == 3'b100);
        out.entry.length = in.entry.length + 5'd1 + {2'b00, disp_size};
        out.body_len = in.body_len + 5'd1 + {2'b00, disp_size};

        if (disp_size != 3'd0) begin
            out.lit1_kind = LIT_DISP;
            out.lit1_size = disp_size;
            out.lit1_sign_extend = (disp_size == 3'd1);
        end

        if (in.pending_imm_size != 3'd0) begin
            if (out.lit1_kind == LIT_NONE) begin
                out.lit1_kind = LIT_IMM;
                out.lit1_size = in.pending_imm_size;
                out.lit1_sign_extend = in.pending_imm_sign_extend;
            end else begin
                out.lit2_kind = LIT_IMM;
                out.lit2_size = in.pending_imm_size;
                out.lit2_sign_extend = in.pending_imm_sign_extend;
            end
        end

        out.pending_imm_size = 3'd0;
        out.pending_imm_sign_extend = 1'b0;
        capture_sib = out;
    end
endfunction

function automatic decoder_work_t capture_literal(
    input decoder_work_t in,
    input logic [31:0]   win,    // literal bytes at offset 0 of this view
    input lit_kind_t     kind,
    input logic [2:0]    size,
    input logic          sign_extend,
    input logic          mirror_disp
);
    decoder_work_t out;
    logic [31:0] value;
    begin
        out = in;
        value = literal_value(win, size, sign_extend);
        if (kind == LIT_IMM) begin
            out.entry.immediate = value;
            if (mirror_disp)
                out.entry.displacement = value;
        end else if (kind == LIT_DISP) begin
            if (in.lit1_kind == LIT_NONE) begin
                unique case (size)
                    3'd1: out.entry.displacement = {out.entry.displacement[31:8], value[7:0]};
                    3'd2: out.entry.displacement = {out.entry.displacement[31:16], value[15:0]};
                    3'd3: out.entry.displacement = {out.entry.displacement[31:24], value[23:0]};
                    default: out.entry.displacement = value;
                endcase
            end else begin
                out.entry.displacement = value;
            end
        end

        if (kind == out.lit1_kind) begin
            out.lit1_kind = LIT_NONE;
            out.lit1_size = 3'd0;
            out.lit1_sign_extend = 1'b0;
            out.lit1_mirror_disp = 1'b0;
        end else begin
            out.lit2_kind = LIT_NONE;
            out.lit2_size = 3'd0;
            out.lit2_sign_extend = 1'b0;
            out.lit2_mirror_disp = 1'b0;
        end
        capture_literal = out;
    end
endfunction

//=============================================================================
// Helpers
//=============================================================================

function automatic logic [4:0] decode_instruction_alu_op(
    input logic       has_0f_in,
    input logic [7:0] opcode_in,
    input logic       has_modrm_in,
    input logic [7:0] modrm_in
);
    logic [1:0] bit_sel;
    begin
        // Ordinary ALU opcodes encode the operation in opcode[5:3]; group
        // forms encode the same three-bit value in ModR/M.reg.
        decode_instruction_alu_op = opcode_in[7] && has_modrm_in
                                  ? {2'b00, modrm_in[5:3]}
                                  : {2'b00, opcode_in[5:3]};

        if (!has_0f_in && (opcode_in[7:4] == 4'h4))
            decode_instruction_alu_op = {4'b1100, opcode_in[3]};
        else if (!has_0f_in && has_modrm_in &&
                 (((opcode_in == 8'hF6 || opcode_in == 8'hF7) &&
                   (modrm_in[5:3] == 3'd2 || modrm_in[5:3] == 3'd3)) ||
                  ((opcode_in == 8'hFE || opcode_in == 8'hFF) &&
                   (modrm_in[5:3] == 3'd0 || modrm_in[5:3] == 3'd1))))
            decode_instruction_alu_op = {3'b110, modrm_in[4:3]};
        else if ((!has_0f_in && opcode_in == 8'h98) ||
                 (has_0f_in && opcode_in[7:4] == 4'hB &&
                  opcode_in[2:1] == 2'b11)) begin
            if (opcode_in[0] || !opcode_in[5])
                decode_instruction_alu_op = opcode_in[3] ? ALU_SEXT : ALU_ZEXT;
            else
                decode_instruction_alu_op = opcode_in[3] ? ALU_SEXT_B : ALU_ZEXT_B;
        end else if (has_0f_in &&
                     ((opcode_in == 8'hA3) || (opcode_in == 8'hAB) ||
                      (opcode_in == 8'hB3) || (opcode_in == 8'hBB) ||
                      (opcode_in == 8'hBA))) begin
            bit_sel = (opcode_in == 8'hBA) ? modrm_in[4:3] : opcode_in[4:3];
            unique case (bit_sel)
                2'b00: decode_instruction_alu_op = ALU_PASS;
                2'b01: decode_instruction_alu_op = ALU_OR;
                2'b10: decode_instruction_alu_op = ALU_ANDN;
                2'b11: decode_instruction_alu_op = ALU_XOR;
            endcase
        end else if (!has_0f_in &&
                     (opcode_in == 8'h37 || opcode_in == 8'h3F))
            decode_instruction_alu_op = opcode_in[3] ? ALU_AAS : ALU_AAA;
        else if (!has_0f_in &&
                     (opcode_in == 8'h27 || opcode_in == 8'h2F))
            decode_instruction_alu_op = opcode_in[3] ? ALU_DAS : ALU_DAA;
    end
endfunction

function automatic flag_op_t decode_flag_op(
    input logic       has_0f_in,
    input logic [7:0] opcode_in
);
    begin
        decode_flag_op = FLAG_OP_NONE;
        if (!has_0f_in) begin
            unique case (opcode_in)
                8'hF5: decode_flag_op = FLAG_OP_CMC;
                8'hF8: decode_flag_op = FLAG_OP_CLC;
                8'hF9: decode_flag_op = FLAG_OP_STC;
                8'hFA: decode_flag_op = FLAG_OP_CLI;
                8'hFB: decode_flag_op = FLAG_OP_STI;
                8'hFC: decode_flag_op = FLAG_OP_CLD;
                8'hFD: decode_flag_op = FLAG_OP_STD;
                default: ;
            endcase
        end
    end
endfunction

function automatic boundary_action_t decode_boundary_action(
    input logic       has_0f_in,
    input logic [7:0] opcode_in,
    input logic       has_modrm_in,
    input logic [7:0] modrm_in
);
    begin
        decode_boundary_action = BOUNDARY_ACTION_NONE;
        if (!has_0f_in) begin
            unique case (opcode_in)
                8'h9d, 8'hcf: decode_boundary_action = BOUNDARY_ACTION_PRESERVE_RF;
                8'h17:        decode_boundary_action = BOUNDARY_ACTION_LOAD_SS;
                8'h8e: begin
                    if (has_modrm_in && modrm_in[5:3] == 3'd2)
                        decode_boundary_action = BOUNDARY_ACTION_LOAD_SS;
                end
                8'hcc, 8'hcd: decode_boundary_action = BOUNDARY_ACTION_SOFT_INT;
                8'hce:        decode_boundary_action = BOUNDARY_ACTION_INTO;
                8'hfb:        decode_boundary_action = BOUNDARY_ACTION_STI;
                default: ;
            endcase
        end
    end
endfunction

function automatic logic [2:0] decode_segment_register(
    input logic       has_0f_in,
    input logic [7:0] opcode_in,
    input logic       has_modrm_in,
    input logic [7:0] modrm_in
);
    begin
        decode_segment_register = 3'd0;
        if (!has_0f_in) begin
            if (opcode_in[7:5] == 3'b000 && opcode_in[2:1] == 2'b11)
                decode_segment_register = {1'b0, opcode_in[4:3]};
            else begin
                unique case (opcode_in)
                    8'h8c, 8'h8e:
                        if (has_modrm_in)
                            decode_segment_register = modrm_in[5:3];
                    8'hc4: decode_segment_register = 3'd0;
                    8'hc5: decode_segment_register = 3'd3;
                    default: ;
                endcase
            end
        end else begin
            unique case (opcode_in)
                8'ha0, 8'ha1: decode_segment_register = 3'd4;
                8'ha8, 8'ha9: decode_segment_register = 3'd5;
                8'hb2:        decode_segment_register = 3'd2;
                8'hb4:        decode_segment_register = 3'd4;
                8'hb5:        decode_segment_register = 3'd5;
                default: ;
            endcase
        end
    end
endfunction

function automatic logic is_prefix(input logic [7:0] b);
    unique case (b)
        8'h26, 8'h2e, 8'h36, 8'h3e,
        8'h64, 8'h65, 8'h66, 8'h67,
        8'hf0, 8'hf2, 8'hf3: is_prefix = 1'b1;
        default: is_prefix = 1'b0;
    endcase
endfunction

function automatic logic [2:0] prefix_seg_code(input logic [7:0] b);
    unique case (b)
        8'h2e: prefix_seg_code = PREFIX_CS;
        8'h36: prefix_seg_code = PREFIX_SS;
        8'h3e: prefix_seg_code = PREFIX_DS;
        8'h26: prefix_seg_code = PREFIX_ES;
        8'h64: prefix_seg_code = PREFIX_FS;
        8'h65: prefix_seg_code = PREFIX_GS;
        default: prefix_seg_code = PREFIX_NOSEG;
    endcase
endfunction

function automatic logic [31:0] literal_value(
    input logic [31:0] bytes,
    input logic [2:0]  size,
    input logic        sign_extend
);
    begin
        unique case (size)
            3'd1: literal_value = sign_extend ? {{24{bytes[7]}}, bytes[7:0]} :
                                                 {24'h0, bytes[7:0]};
            3'd2: literal_value = {16'h0, bytes[15:0]};
            3'd3: literal_value = {8'h0, bytes[23:0]};
            3'd4: literal_value = bytes;
            default: literal_value = 32'h0;
        endcase
    end
endfunction

function automatic logic [2:0] modrm_disp_size(
    input logic       addr32_in,
    input logic [7:0] modrm_in,
    input logic [7:0] sib_in,
    input logic       has_sib_in
);
    if (modrm_in[7:6] == 2'b11)
        modrm_disp_size = 3'd0;
    else if (modrm_in[7:6] == 2'b01)
        modrm_disp_size = 3'd1;
    else if (modrm_in[7:6] == 2'b10)
        modrm_disp_size = addr32_in ? 3'd4 : 3'd2;
    else if (addr32_in && has_sib_in && sib_in[2:0] == 3'b101)
        modrm_disp_size = 3'd4;
    else if (addr32_in && !has_sib_in && modrm_in[2:0] == 3'b101)
        modrm_disp_size = 3'd4;
    else if (!addr32_in && modrm_in[2:0] == 3'b110)
        modrm_disp_size = 3'd2;
    else
        modrm_disp_size = 3'd0;
endfunction

task automatic select_register_fields(
    input  logic        has_0f_in,
    input  logic [7:0]  opcode_in,
    input  logic        has_modrm_in,
    input  logic [7:0]  modrm_in,
    output logic [2:0]  src_reg_sel_out,
    output logic [2:0]  dst_reg_sel_out
);
    begin
        src_reg_sel_out = has_modrm_in ? modrm_in[5:3] : opcode_in[2:0];
        dst_reg_sel_out = has_modrm_in ? (opcode_in[1] ? modrm_in[5:3] :
                                                        modrm_in[2:0]) :
                                         opcode_in[2:0];

        if (has_0f_in && has_modrm_in) begin
            src_reg_sel_out = modrm_in[5:3];
            dst_reg_sel_out = modrm_in[2:0];
            if (opcode_in == 8'h22 || opcode_in == 8'h23 || opcode_in == 8'h26)
                src_reg_sel_out = modrm_in[2:0];
            // P2i Lab: UMOV r8, r/m8 / UMOV r, r/m (0F 12 / 13, the 386 / 486 undocumented
            // moves) go the other way, as MOV 8A / 8B: the source is the r/m field
            if (opcode_in == 8'h12 || opcode_in == 8'h13) begin
                src_reg_sel_out = modrm_in[2:0];
                dst_reg_sel_out = modrm_in[5:3];
            end
        end else if (!has_0f_in) begin
            unique casez (opcode_in)
                8'b00???10?: begin
                    src_reg_sel_out = 3'd0;
                    dst_reg_sel_out = 3'd0;
                end
                8'b00???0??: begin
                    src_reg_sel_out = opcode_in[1] ? modrm_in[2:0] : modrm_in[5:3];
                    dst_reg_sel_out = opcode_in[1] ? modrm_in[5:3] : modrm_in[2:0];
                end
                8'h8a, 8'h8b: begin
                    src_reg_sel_out = modrm_in[2:0];
                    dst_reg_sel_out = modrm_in[5:3];
                end
                8'h8c, 8'h8e: begin
                    src_reg_sel_out = modrm_in[5:3];
                    dst_reg_sel_out = modrm_in[2:0];
                end
                8'h62: begin
                    src_reg_sel_out = modrm_in[5:3];
                    dst_reg_sel_out = modrm_in[2:0];
                end
                8'h8f, 8'hfe, 8'hff: dst_reg_sel_out = modrm_in[2:0];
                8'h63: begin
                    src_reg_sel_out = modrm_in[5:3];
                    dst_reg_sel_out = modrm_in[2:0];
                end
                8'h69, 8'h6b: begin
                    src_reg_sel_out = modrm_in[5:3];
                    dst_reg_sel_out = modrm_in[2:0];
                end
                8'b100000??: dst_reg_sel_out = modrm_in[2:0];
                8'hc0, 8'hc1,
                8'hd2, 8'hd3: dst_reg_sel_out = modrm_in[2:0];
                8'hd0, 8'hd1: begin
                    dst_reg_sel_out = modrm_in[2:0];
`ifdef P2I_CORE_FAST
                    if (modrm_in[7:6] == 2'b11)                  // P2i Lab (shl1): both operands are the register (the other shifts read no source)
                        src_reg_sel_out = modrm_in[2:0];
`endif
                end
                8'h86, 8'h87: begin
                    src_reg_sel_out = modrm_in[5:3];
                    dst_reg_sel_out = (modrm_in[7:6] == 2'b11) ? modrm_in[2:0] :
                                                                    modrm_in[5:3];
                end
                8'hd8, 8'hd9, 8'hda, 8'hdb,
                8'hdc, 8'hdd, 8'hde, 8'hdf: begin
                    src_reg_sel_out = modrm_in[5:3];
                    dst_reg_sel_out = modrm_in[2:0];
                end
                8'b10010???: begin
                    src_reg_sel_out = opcode_in[2:0];
                    dst_reg_sel_out = 3'd0;
                end
                8'b101000??, 8'ha8, 8'ha9: begin
                    src_reg_sel_out = 3'd0;
                    dst_reg_sel_out = 3'd0;
                end
                8'hc6, 8'hc7, 8'hf6, 8'hf7: dst_reg_sel_out = modrm_in[2:0];
                default: ;
            endcase
        end
    end
endtask

endmodule
