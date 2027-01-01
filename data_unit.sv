//
// Data Unit
// Register file, ALU, shifter, multiply/divide, flags and result forwarding
//
`include "z486_platform.svh"
module data_unit
    import z486_pkg::*;
(
    // Clock and reset
    input  logic        clk,
    input  logic        reset_n,

    // Microsequencer: current microword fields and E-stage enables
    input  logic        exec,                   // Execute the current micro-op
    input  logic        shift_exec,             // Execute registered shift control
    input  logic        shift_exec_ns,          // P2i Lab (shplain): the same if nothing stalls
    input  logic        pipeline_advance,        // Advance deferred flag state
    input  logic        repeat_active,
    input  logic [6:0]  aluop,
    input  logic [4:0]  alu_operation,
    input  logic        update_arch_flags,
    input  logic        update_carry,
    input  logic [6:0]  dest,
    input  logic [5:0]  source_field,
    input  logic [5:0]  source_live,             // Timing-selected live source field
    input  logic [5:0]  alu_source,
    input  logic [5:0]  alu_source_live,          // Timing-selected live ALU source
    input  logic        fpu_f8,
    input  logic [2:0]  alu_src_pre,             // P2i Lab (alusrc): the word's ALU source is {OPR_R, DSTREG, SRCREG}
    input  logic [3:0]  gpd_pre,                 // P2i Lab (gpdst): {USTEP_ALU, a register takes the word's value, AL or AH, of the operand's size}
    input  logic        recipe_rni_mem,          //   recipe_rni by the word itself or a load's end, not by a branch's step
    input  logic [7:0]  src_pre,                 // P2i Lab (srcsel): what the word's source field is (ucode_rom.sv, src_pre_predecode)
    output logic [2:0]  irf_ix,                  // P2i Lab (irfix): the register that COUNTR names once this clock's word has run
    input  logic [2:0]  src_ix,                  // P2i Lab (srccpy): the source field's low bits for sf_idx, and the whole field for
    input  logic [27:0] src_tree,                //   the selects of the tree of the other sources (srcoh), in registers of their own
    input  logic [2:0]  alu_ix,                  // P2i Lab (alucpy): the ALU source field's low bits, and the whole field for the tree
    input  logic [5:0]  alu_tree,
    input  logic [31:0] iv_pre,                  // P2i Lab (ivsrc): what the word adds to make an address (z486_pkg.sv, ivs_predecode)
    input  logic        iv_m16,                  //   the word's linear address has a 16-bit offset (address_unit.sv)
    input  logic [31:0] ind_delta,               //   the step of IN+D
    output logic [31:0] iv_a,                    //   the two operands, IND included,
    output logic [31:0] iv_b,
    output logic [15:0] iv_xa,                   //   and their bits 31:16 for the linear address: 0 with a 16-bit offset
    output logic [15:0] iv_xb,
    input  logic [6:0]  shift_aluop,             // ROM-early ALU/jump field for shifter
    input  logic [1:0]  shift_sigma_sel,         // Registered barrel SIGMA selector
    input  logic [3:0]  shift_source_class,      // Predecoded shifter source class
    input  logic [8:0]  shift_src_oh,            // P2i Lab (shsrc): the same source, one bit each
    input  logic [11:0] shift_alu_oh,            // P2i Lab (shalu): the shifter's ALU operand, one bit each
    input  logic [1:0]  shift2_source,           // Predecoded SHIFT2 source
    input  logic        shift_is_shift2,         // Registered ROM SHIFT2 decode
    input  logic        shift_captured,          // P2i Lab: registered captured-source decode
    input  logic [4:0]  shift_pre,               // P2i Lab (shclass): the shifter's operand terms, registered
    input  logic        shift2_capture_ce,       // Advance q_mem -> q operand capture
    input  logic        shift2_next_valid,       // q_mem word is SHIFT2
    input  logic [1:0]  shift2_next_source_a,    // P2i Lab: port A's next word: SHIFT2 source class
    input  logic [1:0]  shift2_next_source_b,    // P2i Lab: port B's next word: SHIFT2 source class
    input  logic        shift2_next_sel_b,       // P2i Lab: port B's word is next (pb_slot)
    input  logic [18:0] shift_next_a,            // P2i Lab (shcap): port A's word: {its ALU source, its source, its ALU/jump field}
    input  logic        shift_uc_carry,          // BSR loop needs carry immediately
`ifdef P2I_CORE_FAST
    input  logic        sh1c_fw,                 // P2i Lab (sh1c): the word in q is a one-word shift's (z486.sv)
    input  logic        sh1c_np,                 // P2i Lab (shplain): what it asks of the shifter's packing, registered at its issue
    input  logic [10:0] sh1c_rt,
    input  logic [6:0]  sh1c_sg,
    input  logic        shp_np,                  // P2i Lab (shfold): and with its count's upper part folded in
    input  logic [28:0] shp_en,
`endif

    // Event control: instruction lifecycle, faults and interrupt delivery
    input  logic        instr_start,            // First cycle of a new instruction
    input  logic        instr_start_jcc,        // P2i Lab (issown): the same, of a Jcc, unless the processor is halted
    input  logic        instr_start_rx,         //   and instr_start once more, for the numbers of the operands' registers
    input  logic        instr_start_ns,         // P2i Lab (sigsel): the same if nothing stalls, faults or jumps (SIGMA's data)
    input  logic        uc_active,
    input  logic        halted,
    input  logic        ifetch_page_fault,
    input  logic        interrupt_entry,
    input  logic        any_fault,
    input  logic        clear_rf,
    input  logic        set_rf,             // P2i Lab (dbrf, z486.sv): simulation only, 0 in the core
    input  logic        gate_detect,
    input  logic        gate_detect_ns,         // P2i Lab (sigsel): if the word runs
    output logic        flags_backup_active,
    input  logic        wr_take,            // P2i Lab (wrflg): the paging unit takes a microcode word's write
    input  logic        wr_fault,           //   that write's page fault

    // Decoder: EX and D2 instruction, operand sizes, stack-operation class (ispval)
    input  dec_entry_t  instr,
    input  dec_entry_t  next_instr,              // D2 instruction for setup lookahead
    input  logic [1:0]  op_size,
    input  logic [1:0]  op_size_sh,              // P2i Lab: equal to op_size, for the shifter only
    input  logic [1:0]  op_size_sc,              // P2i Lab (shpre): the same, a second register
    input  logic [1:0]  op_size_rd,              // P2i Lab: equal to op_size, for the ALU's second operand (rs_alu_*, rl_alu_*, ar_b1 to ar_size)
    input  logic        opsz_ce,                 // P2i Lab (capsz): what op_size is loaded with (z486.sv), unless the processor stalls (opsz_ce):
    input  logic        opsz_iss,                //   the width of an instruction that issues (next_instr),
    input  logic [1:0]  opsz_exec,               //   or what the word in EX leaves
    input  logic [1:0]  srcreg_size,
    input  logic [1:0]  op_size_src,             // Source-mux operand size
    input  logic [1:0]  srcreg_size_src,          // Source-mux register size
    input  logic        is_dword,
    input  logic        is_signed_mul,
    input  logic        stack_op,
    input  logic        stack_dir,
    input  logic        stack_data32,
    input  logic        stack32,

    // Hardwired control: recipe state and deferred recipe commits
    input  logic        recipe_rni,               // Current recipe uStep contains RNI
    input  logic        recipe_rni_nk,            // P2i Lab (mwnk): the same without the x87's rni_kill, for a deferred load or shift
    input  recipe_state_t recipe_state,           // Latched hardwired recipe
    input  logic        recipe_rni_own,           // P2i Lab (gprlast): recipe_rni by the word itself or a branch's step (no x87 answer, no load's end)
    input  logic        recipe_commit_cancel,     // Cancel deferred recipe commit
    input  logic        gwl_go,                   // P2i Lab (gwlane): exec, for the general registers' lanes
    input  logic        gwl_fx,                   //   recipe_commit_cancel, likewise
    input  logic        first_lim,                // P2i Lab (firstlim, z486.sv): the first word of an instruction beyond the code segment's limit
    input  logic        older_commit_cancel,      // P2i Lab (oldc): cancel a commit of an instruction older than the word in EX
    output recipe_pending_write_t recipe_shift_write, // Deferred shift GPR commit
    output logic        recipe_shift_esp,             // P2i Lab (shcesp): ...of the stack pointer (SP or ESP)
    output logic [31:0] recipe_shift_data,          // Deferred shift result
    output recipe_pending_write_t recipe_memory_write, // Deferred load GPR commit

    // Load pipeline: registered VIPT load write-back into the register file
    input  logic        load_wb_valid,             // Registered VIPT load WB
    input  logic        load_issue,                // A direct load issues (it writes back later)
    input  logic        load_pipe_flush,           // In-flight direct loads are dropped
    input  logic [2:0]  load_wb_dst,
    input  logic [7:0]  load_wb_woh,               // P2i Lab (splitw): the register it names, one bit each
    input  logic [1:0]  load_wb_size,
    input  logic [31:0] load_wb_data,
    input  logic        load_wb_is_alu,          // Registered memory operand feeds shared ALU
    input  logic [7:0]  load_wb_fwd_mask,        // Registered: valid, not ALU, byte-normalized dst
    input  logic        load_wb_fwd_v,           // P2i Lab (eatwo): the same, as a valid bit and a number (registers)
    input  logic [2:0]  load_wb_fwd_ix,
    input  logic [2:0]  load_wb_fwd_vc,          // P2i Lab (ldeq): the valid bit again, for the readers of {the shifter, SRCREG, DSTREG}
    input  logic [4:0]  load_wb_alu_op,
    input  logic        load_wb_noreg,           // P2i Lab (cmpd): CMP / TEST, flags only
    input  logic        load_wb_rev,             //   memory minus the other operand
    input  logic        load_wb_kcf,             // P2i Lab (rmw1): INC, DEC [m]: CF stays
    output logic [31:0] load_wb_st_data,         //   a read-modify-write's result
    input  logic        load_alu_dst_capture,    // Capture destination GPR at EX/WB boundary
    input  logic [2:0]  load_alu_dst_capture_dst,
    input  logic [1:0]  load_alu_dst_capture_size,
    input  logic [31:0] load_alu_dst_capture_data,
    input  logic        load_cap_ex,             // P2i Lab (wbcap): the capture is of the load in EX, its dword is load_cap_raw
    input  logic        load_cap_w2,              // P2i Lab (capw): the upper bit of the captured register's number
    input  logic [7:0]  load_cap_oh,              // P2i Lab (capreg): the captured register, one bit each (a register)
    input  logic [7:0]  load_cap_oh2,             // P2i Lab (ckl): the same, a second register
    input  logic [31:0] load_cap_raw,            //   the L1's dword
    input  logic [16:0] load_cap_byt,            //   P2i Lab (hvfold): {its sign, the operand's second byte, the first one}, placed in the L1
    input  logic [1:0]  load_cap_lane,           //   the operand's first byte in it
    input  logic [1:0]  load_cap_msize,          //   the operand's size
    input  logic        load_cap_sx,             //   sign-extended (MOVSX)
    input  logic [31:0] load_cap_slow,           //   else the operand, formatted
    input  logic [3:0]  load_cap_fk,             //   P2i Lab (capmis): {a load waits for its line; its operand is a double word, a byte; sign-extended}
    input  logic [32:0] load_cap_fil,            //   that line's double word: {bits 31:16, the operand's sign, its second byte, its first one}
    input  logic [31:0] load_cap_oth,            //   the other two slow sources' operand, formatted
    input  logic        load_alu_dst_capture_imm,    // P2i Lab (cmpd): capture this immediate
    input  logic [31:0] load_alu_dst_capture_immval, //   instead of the destination GPR

    // Shorters (US5142635): bypasses around the register file
    input  gpr_forward_t dly_gpr_forward,        // RNI-delay GPR bypass
    input        [7:0]  dly_gpr_mask,           // P2i Lab (hzmask, below): the register that it writes, one bit each
    input  logic [2:0]  dly_src,                  // P2i Lab (eafwd): its source: 1 SIGMA, 2 OPR_R, 3 COUNTR, 4 all ones, 0 zero
    output logic [31:0] eflags_fwd,               // Current-cycle flag forwarding
    output logic        branch_condition_true,    // Selected forwarded Jcc condition
    output logic        branch_condition_be,      // P2i Lab (flushtwo): the same, for the units behind D2

    // Segmentation: I-bus base/index reads and address registers
    input  gpr_ref_t    ea_base,                 // Address-unit base GPR reference
    input  gpr_ref_t    ea_index,                // Address-unit index GPR reference
    input  logic [1:0]  ea_vk,                   // P2i Lab (eavld): whether the address has {an index, a base}: registers of their own (address_unit.sv)
    input  logic [2:0]  ea_base_cmp,              // P2i Lab (eafold): copies of their numbers, for the writers' compares
    input  logic [2:0]  ea_index_cmp,
    input  logic [19:0] ea_sel_b,                 // P2i Lab (easel): what stands in the address's two terms (address_unit.sv)
    input  logic [17:0] ea_sel_x,
    input  logic [31:0] ea_disp,                  //   the address's displacement
    output logic [31:0] ea_base_value,            // Base GPR value for address unit
    output logic [31:0] ea_index_value,           // Index GPR value for address unit
    output logic [31:0] ea_base_sum,              // P2i Lab (eahit): the same two as the address's terms: the base, or ea_partial
    output logic [31:0] ea_index_sum,             //   in the split's second clock; the index, or the displacement then (eafold)
    input  logic [31:0] ea_partial,
    input  logic        ea_split,                 //   the split's second clock
    input  logic        ea_a16,                   // P2i Lab (linsel): the address has 16 bits: its terms have no bits 31:16
    input  logic        dly_live,                 //   the RNI delay slot runs its word
    input  logic        dly_own,                  // P2i Lab (slotown): the same at an issue, a register beside the address's sum
    input  logic [3:0]  dly_w,                    //   which writes {bytes 3-2, byte 1, byte 0, byte 1 from byte 0}
    input  logic [31:0] forwarded_esp,            // ESP including pending stack update
    input  logic [1:0]  esp_k,                    // P2i Lab (sgesp): that is {SIGMA, a value about to be written to ESP}, else ESP itself
    input  logic [31:0] esp_new,                  //   that value
    output logic [7:0]  pend_write_mask,          // GPRs a late producer writes on this edge
    input  logic        ldf_commit,               // P2i Lab: a descriptor load skips its tail: TMPC <- OPR_R (5D9, 5DE, 5DF)
    input  logic        ldf_sigma,                //   ... and SIGMA <- TMPD (5D9 only)
    input  logic        ldf_sigma_ns,             // P2i Lab (sigsel): the same if the word runs
    input  logic        fmv_tmpb,                 // P2i Lab (fmv): the word also puts SIGMA into TMPB
    input  logic        fmv_tmpc,                 // P2i Lab (fmv): ... into TMPC
    input  logic        fmv_count,                // P2i Lab (fmv): ... and takes a double word's elements off COUNTR
    input  logic        fst_rep,                  // P2i Lab (fst): REP STOS's element, written a clock ago, fills OPR_W
    input  logic        scd_word,                 // P2i Lab (scd): REP SCAS's short loop decides:
    input  logic        scd_ok,                   // ...this double word is done: TMPC <- SIGMA,
    input  logic        scd_hit,                  // ...or the scan ends at its byte
    input  logic [1:0]  scd_idx,                  //    scd_idx,
    input  logic [2:0]  scd_sub,                  // ...and COUNTR less the elements passed
    input  logic        scd_nodec,                // P2i Lab (scd): the DECNTR of 23D does nothing, behind that loop
    input  logic        x87_reg_commit,           // a direct register-form x87 op records FIP/FCS/FOP
    input  logic        x87_store_commit,         // a direct m32 store records FIP/FCS:FOP/operand
    input  logic        x87_load_commit,          // P2i Lab: a direct m32 load does the same
    input  logic        x87_reg_ns,               // P2i Lab (ptrlast): x87_reg_commit, as if the word ran
    input  logic        x87_mem_ns,               //   x87_store_commit or x87_load_commit, likewise
    input  logic        x87_dl_commit,            // P2i Lab (dl): ...one that goes as a direct load, in the clock its operand comes
    input  logic [31:0] ind,
    input  logic [31:0] ea,

    // Segmentation and protection: selectors, descriptor and protection sources
    input  logic [15:0] es,
    input  logic [15:0] cs,
    input  logic [15:0] ss,
    input  logic [15:0] ds,
    input  logic [15:0] fs,
    input  logic [15:0] gs,
    input  logic [15:0] ldtr,
    input  logic [15:0] tr,
    input  logic [2:0]  seg_reg_sel,
    input  logic [31:0] desc_raw_hi,
    input  logic [31:0] slctr,
    input  logic [31:0] protun,
    input  logic        pe,
    input  logic [1:0]  cpl,
    output logic [31:0] protection_source_value, // Source value for protection unit
    output logic        protection_source_low16_nonzero,
    output logic [15:0] cs_source_value,          // Source value for CS updates

    // Cache and bus unit: memory operand in (R bus) and write data out
    input  logic [31:0] opr_r,
    output logic [31:0] opr_w,

    // Control registers and restart state read as microcode sources
    input  logic [31:0] eip,
    input  logic [31:0] cr0,
    input  logic [31:0] cr2,
    input  logic [31:0] dr6,
    input  logic [31:0] dr7,
    input  logic [31:0] tmpeip,
    input  logic [31:0] tmpesp,

    // Register file, internal registers and flags (datapath state)
    output logic [31:0] eax,
    output logic [31:0] ecx,
    output logic [31:0] edx,
    output logic [31:0] ebx,
    output logic [31:0] esp,
    output logic        esp16_keep,              // P2i Lab (roomq): ESP's low half keeps its value on this edge;
    output logic        esp16_sig,               //   or takes SIGMA's (a push, a pop, a call);
    output logic        esp16_ld,                //   or a direct load's (a return)
    output logic        esp32_ld,                // P2i Lab (xdown): that load writes its upper half too
    output logic        esp32_ai,                // P2i Lab (espold): ESP takes the sum or the difference of itself and a byte;
    output logic        esp32_bp,                //   or EBP's value, as the register holds it
    output logic [31:0] esp_start,               // P2i Lab (espst): ESP as the instruction in EX finds it: with an older one's write that lands on this edge
    output logic        esp_late,                //   an older direct load writes ESP on this edge
    input  logic        load_wb_ret,             //   the load that ends is a direct return's: that ESP is its own
    output logic [31:0] ebp,
    output logic [31:0] esi,
    output logic [31:0] edi,
    output logic [31:0] tmpc,
    output logic [31:0] tmpg,
    output logic [31:0] countr,
    output logic [31:0] eflags,
    output logic [31:0] uc_flags,
    output logic [31:0] flags_backup,

    // E-stage results
    output logic [31:0] sigma,
    output logic [31:0] alu_result,
    output logic [31:0] shift_result,
    output logic [31:0] muldiv_result,
    output logic        div_overflow,
    output logic        div_overflow_ns,          // P2i Lab (seqtgt)
    output logic [31:0] alu_src,
    output logic [31:0] alu_src_hold,             // Registered ALU source operand
    output logic [31:0] source_value_live,        // Selected microcode source value
    output logic [31:0] alu_source_value_live,    // Selected ALU-source value
    output logic [31:0] seg_sval,                 // P2i Lab (segsrc): the first operand of a word that writes a descriptor, a table's base or CR0
    output logic [31:0] seg_tval,                 //   the second one of SDES and SDEL
    output logic [31:0] dest_value
);
logic popatss_off_sim = 1'b0;                                    // P2i Lab (popatss, below)
// synthesis translate_off
initial if ($test$plusargs("p2i_popatss_off")) popatss_off_sim = 1'b1;
// synthesis translate_on

logic iretrf_off_sim = 1'b0;               // P2i Lab (iretrf, 2026-12-23), at the write of FLAGS
// synthesis translate_off
initial if ($test$plusargs("p2i_iretrf_off")) iretrf_off_sim = 1'b1;
// synthesis translate_on
logic [3:0] spc_break_sim = 4'd0;          // P2i Lab (protsrc; see z486.sv, fladd): broken versions 3 and 4
// synthesis translate_off
initial if (!$value$plusargs("p2i_spc_break=%d", spc_break_sim)) spc_break_sim = 4'd0;
// synthesis translate_on
logic rmss_off_sim = 1'b0;                 // P2i Lab (rmss, address_unit.sv)
// synthesis translate_off
initial if ($test$plusargs("p2i_rmss_off")) rmss_off_sim = 1'b1;
// synthesis translate_on

logic [31:0] alu_dst;
logic [31:0] alu_flags;
logic        alu_zsp_update;
logic [31:0] load_wb_commit_data;
logic        load_wb_alu_exec;
logic        load_wb_alu_commit;
logic [31:0] load_wb_alu_result;
logic [31:0] load_wb_alu_flags;
logic [31:0] load_wb_dst_base_r;
logic [31:0] load_wb_forward_data_r;

logic [31:0] tmpb, tmpd, tmpe, tmpf, tmph;
logic [31:0] csopcd, fsveip, oproff;
// P2i Lab (fptr, 2026-12-10): the x87 pointers, as a 486 keeps them. The 80386 routines store
// and load them from three registers: FSVeIP (FIP, the offset of the instruction's first byte,
// prefixes included), CSOPCD and OPROFF (FDP, the operand offset). The FNSTENV / FNSAVE routines
// read CSOPCD 15:0 as FCS and CSOPCD 31:16 as FDS (402-406: the FDS word and, in real mode, the
// linear FDP); so CSOPCD = FDS << 16 | FCS here, and the last opcode FOP (11 bits) has a register
// of its own, x87_fop (the 80386 kept it in TMPF, a temporary that other routines overwrite).
// The image words that carry FOP read it through SRC_X87_FOPRAW (real mode, 423) and
// SRC_X87_CSFOP (32-bit protected mode, 431); FLDENV / FRSTOR load it through DEST_X87_FOPIMG
// (real mode, 487) and DEST_X87_FOPHI (protected mode, 49D). A non-control instruction records
// them: the direct paths below (x87_reg_commit, x87_load_commit, x87_store_commit) and the
// 80386 routines (DEST_X87_RECREG at 4CF and 3D6, DEST_X87_RECMEM at 502, 532 and 56B, with
// FSVeIP and OPROFF from their own words); a register form sets FDP = 0 and FDS = DS (Linux
// math-emu, written against a real 80486); FNINIT (3D6) and FNSAVE (44A / 452, once stored:
// DEST_X87_SAVECLR) clear them all. Before: FIP read 0 (SRC 1Bh had no wiring), the FDS word and
// the real-mode FDP held FOP, the real-mode FOP was taken from a byte order TMPF did not have,
// register forms kept FDP and stored FDS = 0, FENI / FDISI / FSETPM recorded nothing, FNINIT and
// FNSAVE cleared nothing, a protected-mode FLDENV dropped FOP.
logic [10:0] x87_fop;
logic [15:0] x87_mem_sel;            // the memory operand's segment selector (FDS of a memory form)
always_comb begin
    case (instr.mem_seg)
        SEG_ES:  x87_mem_sel = es;
        SEG_CS:  x87_mem_sel = cs;
        SEG_SS:  x87_mem_sel = ss;
        SEG_FS:  x87_mem_sel = fs;
        SEG_GS:  x87_mem_sel = gs;
        default: x87_mem_sel = ds;
    endcase
end
// FNINIT (DB E3) and the two instructions that leave the pointers (FNCLEX DB E2, FNSTSW AX DF E0)
// among the register forms that reach DEST_X87_RECREG; FNSAVE (DD /6) for DEST_X87_SAVECLR
wire x87_fop_fninit = (instr.fop == 11'h3E3);
wire x87_fop_keep   = (instr.fop == 11'h3E2) || (instr.fop == 11'h7E0);
wire x87_fop_fnsave = (instr.fop[10:8] == 3'b101) && (instr.fop[7:6] != 2'b11) &&
                      (instr.fop[5:3] == 3'b110);
logic [2:0] src_reg_sel_r;           // EX-local copies of issued GPR selectors
logic [2:0] dst_reg_sel_r;
logic [2:0] recipe_shift_widx;       // Byte-normalized deferred-shift GPR
logic [7:0] recipe_memory_dst_onehot;// Byte-normalized deferred-load GPR
logic [1:0] recipe_memory_mode;      // Byte-low/high, word, or dword merge

always_ff @(posedge clk) begin
    if (!reset_n) begin
        src_reg_sel_r <= 3'd0;
        dst_reg_sel_r <= 3'd0;
    end else if (instr_start_rx) begin                                           // (issown)
        src_reg_sel_r <= next_instr.src_reg_sel;
        dst_reg_sel_r <= next_instr.dst_reg_sel;
    end
end

logic [31:0] shift_setup_result;
logic [31:0] shift_setup_rest;          // P2i Lab (sgrest)
logic        shift_setup_fill;
logic [1:0]  shift_data_size;
logic        shift_count_nonzero;
logic        shift_bit_test_cf;

logic        muldiv_sigma_write;
logic [31:0] muldiv_sigma_value;
logic        muldiv_tmpb_write;
logic [31:0] muldiv_tmpb_value;
logic        muldiv_counter_early_exit;
logic        muldiv_quotient_zero;
logic [5:0]  muldiv_div_flags;
logic        muldiv_flag_overflow;
logic        muldiv_imul_overflow;
`ifdef P2I_CORE_FAST
wire         div_dbl;                     // P2i Lab (div2): the division's step makes two bits
`endif
`ifdef P2I_CORE_FAST
logic [31:0] fmul_sigma_value;          // P2i Lab (fmul): mul_div's product for SIGMA (sg_fmul)
`endif

logic sh_flags_commit;
logic sh_flags_we_zsp;
logic sh_flags_we_of;
logic sh_flags_cf;
logic sh_flags_of;
logic sh_flags_zf;
logic sh_flags_sf;
logic sh_flags_pf;
logic [31:0] sh_flags_raw;                      // P2i Lab (condlast)
logic [2:0]  sh_flags_lanes;

logic        flag2_eflags_p;
logic        flag2_ucflags_p;
logic [31:0] flag2_result_r;
logic        flag2_cf_r;
logic        flag2_af_r;
logic        flag2_of_r;
logic        flag2_zsp_r;
logic [1:0]  flag2_size_r;
logic        clear_if_pending;
// P2i Lab (ifpend, 2026-12-23): an interrupt gate's "clear IF" (CLI, 8CB) waits for CLT. When the delivery was refused in between (a bad
// selector, SS0, the stack), it stayed pending, and the fault that followed lost IF even through a trap gate. Each delivery begins with
// FLGSBA (8B4): it forgets what a refused one left. +p2i_ifpend_off (simulation only): as before.
logic        ifpend_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ifpend_off")) ifpend_off_sim = 1'b1;
// synthesis translate_on

//=============================================================================
// Operand selection and EA forwarding
//=============================================================================

function automatic logic [31:0] read_gpr_value(
    input logic [2:0] reg_sel,
    input logic [1:0] size
);
    case (size)
        2'd0: begin
            case (reg_sel)
                3'd0: read_gpr_value = {24'd0, eax[7:0]};
                3'd1: read_gpr_value = {24'd0, ecx[7:0]};
                3'd2: read_gpr_value = {24'd0, edx[7:0]};
                3'd3: read_gpr_value = {24'd0, ebx[7:0]};
                3'd4: read_gpr_value = {24'd0, eax[15:8]};
                3'd5: read_gpr_value = {24'd0, ecx[15:8]};
                3'd6: read_gpr_value = {24'd0, edx[15:8]};
                3'd7: read_gpr_value = {24'd0, ebx[15:8]};
            endcase
        end
        2'd1: begin
            case (reg_sel)
                3'd0: read_gpr_value = {16'd0, eax[15:0]};
                3'd1: read_gpr_value = {16'd0, ecx[15:0]};
                3'd2: read_gpr_value = {16'd0, edx[15:0]};
                3'd3: read_gpr_value = {16'd0, ebx[15:0]};
                3'd4: read_gpr_value = {16'd0, esp[15:0]};
                3'd5: read_gpr_value = {16'd0, ebp[15:0]};
                3'd6: read_gpr_value = {16'd0, esi[15:0]};
                3'd7: read_gpr_value = {16'd0, edi[15:0]};
            endcase
        end
        default: begin
            case (reg_sel)
                3'd0: read_gpr_value = eax;
                3'd1: read_gpr_value = ecx;
                3'd2: read_gpr_value = edx;
                3'd3: read_gpr_value = ebx;
                3'd4: read_gpr_value = esp;
                3'd5: read_gpr_value = ebp;
                3'd6: read_gpr_value = esi;
                3'd7: read_gpr_value = edi;
            endcase
        end
    endcase
endfunction

localparam logic [1:0] EA_FWD_BLO = 2'd0;
localparam logic [1:0] EA_FWD_BHI = 2'd1;
localparam logic [1:0] EA_FWD_W   = 2'd2;
localparam logic [1:0] EA_FWD_D   = 2'd3;

// Form the plain-load architectural value once at WB.  The destination's
// prior full-width value was captured from the EX token one cycle earlier, so
// byte/word merging does not select the GPR bank from the live WB destination
// on the timing-critical successor-EA path.
function automatic logic [31:0] merge_load_forward(
    input logic [31:0] base,
    input logic [31:0] data,
    input logic [2:0]  dst,
    input logic [1:0]  size
);
    if (size == 2'd0)
        merge_load_forward = dst[2]
            ? {base[31:16], data[7:0], base[7:0]}
            : {base[31:8], data[7:0]};
    else if (size == 2'd1)
        merge_load_forward = {base[31:16], data[15:0]};
    else
        merge_load_forward = data;
endfunction

wire [31:0] load_wb_forward_data = load_wb_forward_data_r;
wire [2:0] load_wb_widx = (load_wb_size == 2'd0)
                         ? {1'b0, load_wb_dst[1:0]} : load_wb_dst;

// Pending GPR writes: the i486's single writeback path with its E->D2 and
// WB->E bypasses. Every late producer names its byte-normalized destination
// as a one-hot; two forwarded register views are formed once from them and
// every reader indexes a view, instead of each read comparing every producer.
//   EX view  (operand reads)  plain-load WB data, then the ROM load commit
//   EA view  (D2 base/index)  delay-slot write, else deferred shift, else
//                             plain-load WB data
//   capture view (direct-load destination base) the EX view, then a deferred
//                             shift, then the delay-slot write, each merged
//                             at its width: the capture edge is the edge these
//                             commits land on
// A plain load's WB value is already merged with its destination's prior
// value; an M3 ALU result is not forwarded (its readers are interlocked).
// Registered with the WB token so the forwarding selects start at a flop.
wire [7:0] pend_load_mask  = load_wb_fwd_mask;
// synthesis translate_off
always_ff @(posedge clk)
    if (reset_n && (load_wb_fwd_mask !==
                    ((load_wb_valid && !load_wb_is_alu && !load_wb_noreg) ? (8'h01 << load_wb_widx) : 8'h00)))      // (dl: noreg)
        $fatal(1, "LOAD WB FORWARD MASK MISMATCH: %b", load_wb_fwd_mask);
// synthesis translate_on
// P2i Lab (timing study 8, memfwd): recipe_memory_write.valid ? recipe_memory_dst_onehot : 0,
// as a register of its own (written beside them, after the deferred recipe commits below).
logic [7:0] pend_mem_mask_r;
wire [7:0] pend_mem_mask   = pend_mem_mask_r;
// P2i Lab (hzmask, timing only, 2026-12-23): THE REGISTERS THAT A LATE WRITE CHANGES, one bit each, straight from registers. A shift's and a
// delay slot's register numbers were decoded here, two gates in front of the question whether the instruction in D2 uses such a
// register in its address, on the slowest paths of several compiles. The two masks are formed a clock before, with the numbers.
// Check "P2I HZMASK" (simulation): in every clock the former masks. +p2i_hzmask_break=N (simulation only, broken versions for it): 1, a
// shift of AH to BH counts for SP to DI; 2, the delay slot's register without its lowest bit.
logic [7:0] pend_shift_mask_r;
wire [7:0] pend_shift_mask = pend_shift_mask_r;
wire [7:0] pend_dly_mask   = dly_gpr_mask;
logic [1:0] hzmask_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_hzmask_break=%d", hzmask_break_sim)) hzmask_break_sim = 2'd0;
longint     p2i_hzm_n [2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ((pend_shift_mask !== (recipe_shift_write.valid ? (8'h01 << recipe_shift_widx) : 8'h00)) ||
        (pend_dly_mask !== (dly_gpr_forward.valid ? (8'h01 << dly_gpr_forward.dst) : 8'h00)))
        $fatal(1, "P2I HZMASK MISMATCH: a shift writes %b (valid %b register %0d), a delay slot %b (%b %0d)", pend_shift_mask, recipe_shift_write.valid,
               recipe_shift_widx, pend_dly_mask, dly_gpr_forward.valid, dly_gpr_forward.dst);
    p2i_hzm_n[0] <= p2i_hzm_n[0] + longint'(recipe_shift_write.valid);
    p2i_hzm_n[1] <= p2i_hzm_n[1] + longint'(dly_gpr_forward.valid);
end
final $display("[data_unit] hzmask coverage: clocks with a late shift %0d, with a delay slot's write %0d", p2i_hzm_n[0], p2i_hzm_n[1]);
// synthesis translate_on

// P2i Lab (oprlast, timing only, 2026-12-17): OPR_R, a ROM load's data, comes from the paging unit's side of the chip, one
// of the last signals of the clock behind the load. It stood in front of every register read: the EX views, the register's
// selection, the format, the operand trees. The reads are made without it (gpr_ld: the register, or the plain load's
// data); which bytes of a read it replaces is found beside them, from registers alone (opr_lanes: the pending load's
// register and mode, the read's register and size); its bytes go in behind the trees, in one LUT (opr_put). The registers
// that the microcode names itself (the ALU source's codes 0-7; the source field's 0-7, 28h, 2Ah, 31h and 39h) are read
// through one port per tree. The EX views are the checks' reference. +p2i_oprlast_break=N (simulation only, broken versions
// for them): 1, a read of AH..BH takes OPR_R's low byte behind a word or dword load; 2, the ALU tree's own registers miss
// the load; 3, the source tree's DSTREG misses it; 4, the shifter's halves miss the upper half of a dword.
logic [2:0] oprlast_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_oprlast_break=%d", oprlast_break_sim)) oprlast_break_sim = 3'd0;
// synthesis translate_on
function automatic logic [31:0] gpr_ld(input logic [2:0] r);
    gpr_ld = pend_load_mask[r] ? load_wb_forward_data : read_gpr_value(r, 2'd2);
endfunction
// {bytes 3 and 2 from OPR_R's own; byte 1 from OPR_R's byte 1, from its byte 0; byte 0 from OPR_R's byte 1, from its byte 0}
wire opl_bhi = (recipe_memory_mode == EA_FWD_BHI);       // (outside the function: Quartus 17 stops on a state compared in one)
wire opl_d   = (recipe_memory_mode == EA_FWD_D);
wire opl_wd  = opl_d || (recipe_memory_mode == EA_FWD_W);
wire opl_b1  = (oprlast_break_sim == 3'd1);
function automatic logic [4:0] opr_lanes(input logic [2:0] sel, input logic [1:0] size);
    logic pm, hi;
    begin
        pm = (size == 2'd0) ? pend_mem_mask_r[{1'b0, sel[1:0]}] : pend_mem_mask_r[sel];
        hi = (size == 2'd0) && sel[2];
        opr_lanes = {pm && size[1] && opl_d,
                     pm && (size != 2'd0) && opl_wd,
                     pm && (size != 2'd0) && opl_bhi,
                     pm && hi && opl_wd && !opl_b1,
                     pm && (hi ? (opl_bhi || (opl_b1 && opl_wd)) : !opl_bhi)};
    end
endfunction
function automatic logic [31:0] opr_put(input logic [31:0] base, input logic [4:0] lanes);
    opr_put = {lanes[4] ? opr_r[31:16] : base[31:16],
               lanes[2] ? opr_r[7:0] : lanes[3] ? opr_r[15:8] : base[15:8],
               lanes[0] ? opr_r[7:0] : lanes[1] ? opr_r[15:8] : base[7:0]};
endfunction

logic [31:0] gpr_ex_view [0:7];            // (simulation: the checks read it)
// synthesis translate_off
always_comb begin
    logic [31:0] current, merged;
    for (int r = 0; r < 8; r++) begin
        current = read_gpr_value(3'(r), 2'd2);

        merged = pend_load_mask[r] ? load_wb_forward_data : current;
        if (pend_mem_mask[r])
            case (recipe_memory_mode)
                EA_FWD_BLO: merged = {merged[31:8], opr_r[7:0]};
                EA_FWD_BHI: merged = {merged[31:16], opr_r[7:0], merged[7:0]};
                EA_FWD_W:   merged = {merged[31:16], opr_r[15:0]};
                default:    merged = opr_r;
            endcase
        gpr_ex_view[r] = merged;
    end
end
// synthesis translate_on

// P2i Lab (rshare, 2026-12-16): the two registers the instruction in execution names (DSTREG and SRCREG) are read once,
// from the EX views, for every operand tree: the shifter (shvw, timing study 8), the ALU source, the source field and the
// shift count. Each of them read its register for itself (an eight-way select, the two forwards, the size in front of the
// select). The two halves, registers 0-3 and 4-7, are selected by the register's bits 1:0 (flops), and each reader formats
// them to its own size with the register's bit 2 (shvw_format). read_gpr_load_forwarded(r, s), kept for the checks, is the
// same value ("P2I RSHARE MISMATCH" below).
// (oprlast: rsb_* without OPR_R, for the operand trees; shvw_* with it, for the shifter)
logic [1:0] shreg_break_sim = 2'd0;       // (its values: below)
// P2i Lab (shreg, timing only, 2026-12-17): the register alone (rg_*) and whether the plain load's data replace it (pl_*), one LUT
// each: the shifter's halves (shvw_*, below) take them, the load's data and OPR_R in one more.
// P2i Lab (regcpy, timing only, 2026-12-23): THE OPERANDS' REGISTER NUMBERS, ONCE FOR EACH HALF OF EACH READ PORT. dst_reg_sel_r had 111 readers,
// 66 of them here (two halves of 32 bits and their loads' masks) and the rest at the writes and in the held results: its first hop took up to
// 1.9 ns, in front of every operand. Now each half has the number's two low bits in registers of its own (preserved), loaded with it.
// Check "P2I REGCPY". +p2i_regcpy_break (simulation only, a broken version for it): the first operand's upper half follows D2 in every clock.
logic regcpy_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_regcpy_break")) regcpy_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP reg [1:0] dst_ix_lo, dst_ix_hi, src_ix_lo, src_ix_hi;
always_ff @(posedge clk) begin
    if (!reset_n) begin
        {dst_ix_lo, dst_ix_hi, src_ix_lo, src_ix_hi} <= 8'd0;
    end else begin
        if (instr_start_rx) begin                                                // (issown)
            dst_ix_lo <= next_instr.dst_reg_sel[1:0];
            src_ix_lo <= next_instr.src_reg_sel[1:0];
            src_ix_hi <= next_instr.src_reg_sel[1:0];
        end
        if (instr_start_rx || regcpy_break_sim) dst_ix_hi <= next_instr.dst_reg_sel[1:0];
    end
end
// synthesis translate_off
longint p2i_rgc_n = 0;
always @(posedge clk) if (reset_n) begin
    if ({dst_ix_lo, dst_ix_hi, src_ix_lo, src_ix_hi} !== {{2{dst_reg_sel_r[1:0]}}, {2{src_reg_sel_r[1:0]}}})
        $fatal(1, "P2I REGCPY MISMATCH: registers %0d and %0d, the read ports' copies %0d %0d and %0d %0d", dst_reg_sel_r, src_reg_sel_r, dst_ix_lo,
               dst_ix_hi, src_ix_lo, src_ix_hi);
    if (instr_start && ({next_instr.dst_reg_sel, next_instr.src_reg_sel} != {dst_reg_sel_r, src_reg_sel_r})) p2i_rgc_n <= p2i_rgc_n + 1;
end
final $display("[data_unit] regcpy coverage: instructions that name other registers than the one before %0d", p2i_rgc_n);
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] rg_dst_lo = read_gpr_value({1'b0, dst_ix_lo}, 2'd2);
`Z486_KEEP_NODE wire [31:0] rg_dst_hi = read_gpr_value({1'b1, dst_ix_hi}, 2'd2);
`Z486_KEEP_NODE wire [31:0] rg_src_lo = read_gpr_value({1'b0, src_ix_lo}, 2'd2);
`Z486_KEEP_NODE wire [31:0] rg_src_hi = read_gpr_value({1'b1, src_ix_hi}, 2'd2);
// P2i Lab (ldeq, timing only, 2026-12-24): DOES THE PLAIN LOAD'S DATA STAND FOR THIS REGISTER? The answer was picked out of the load's mask by the
// register's number, one gate and its 32 readers in front of every operand: the start of the slowest ways to a shift's result, SIGMA and the
// descriptor registers. The two numbers are compared a clock before, as they will be: the load's is that of the one in EX, the register's the next
// instruction's when it issues, else its own (ldq_*, a register for each half of each read port); the load's valid bit, which comes with the L1's
// hit, has a copy for each port (load_wb_fwd_vc). The two enter the gate that chooses. The same in every clock: check "P2I LDEQ" (simulation).
// +p2i_ldeq_break=N (simulation only, broken versions for it): 1, DSTREG's upper half is compared without the number's lowest bit; 2, an
// instruction that stays is compared with the next one's register; 3, SRCREG's copy of the valid bit is lost.
logic [1:0] ldeq_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_ldeq_break=%d", ldeq_break_sim)) ldeq_break_sim = 2'd0;
// synthesis translate_on
wire [2:0] ldq_n  = {load_cap_w2, load_alu_dst_capture_dst[1:0]};                // the register of the load in EX (its number in the next clock: load_wb_fwd_ix)
wire       ldq_is = instr_start || (ldeq_break_sim == 2'd2);
`Z486_KEEP_NODE wire [3:0] ldq_i = {ldq_n == {1'b1, next_instr.src_reg_sel[1:0]}, ldq_n == {1'b0, next_instr.src_reg_sel[1:0]},           // if the next one issues
                                    (ldq_n ^ {2'b00, (ldeq_break_sim == 2'd1) && (ldq_n[0] != next_instr.dst_reg_sel[0])}) == {1'b1, next_instr.dst_reg_sel[1:0]},
                                    ldq_n == {1'b0, next_instr.dst_reg_sel[1:0]}};
`Z486_KEEP_NODE wire [3:0] ldq_h = {ldq_n == {1'b1, src_ix_hi}, ldq_n == {1'b0, src_ix_lo}, ldq_n == {1'b1, dst_ix_hi}, ldq_n == {1'b0, dst_ix_lo}};   // if not
`Z486_KEEP reg ldq_src_hi, ldq_src_lo, ldq_dst_hi, ldq_dst_lo;
always_ff @(posedge clk) {ldq_src_hi, ldq_src_lo, ldq_dst_hi, ldq_dst_lo} <= ldq_is ? ldq_i : ldq_h;
`ifdef P2I_CORE_FAST
`Z486_KEEP reg ldq_sh_hi, ldq_sh_lo;                                               // (shfold: DSTREG's once more, beside the shifter)
always_ff @(posedge clk) {ldq_sh_hi, ldq_sh_lo} <= ldq_is ? ldq_i[1:0] : ldq_h[1:0];
`endif
wire       ldv_dst = load_wb_fwd_vc[0], ldv_src = load_wb_fwd_vc[1] && (ldeq_break_sim != 2'd3);
// synthesis translate_off
longint p2i_ldq_n [0:3] = '{default: 0};
wire [3:0] p2i_ldq_new = {ldv_src && ldq_src_hi, ldv_src && ldq_src_lo, ldv_dst && ldq_dst_hi, ldv_dst && ldq_dst_lo};
wire [3:0] p2i_ldq_old = {pend_load_mask[{1'b1, src_ix_hi}], pend_load_mask[{1'b0, src_ix_lo}], pend_load_mask[{1'b1, dst_ix_hi}], pend_load_mask[{1'b0, dst_ix_lo}]};
always @(posedge clk) if (reset_n) begin
    if ((p2i_ldq_new !== p2i_ldq_old) || (load_wb_fwd_vc !== {3{load_wb_fwd_v}}))
        $fatal(1, "P2I LDEQ MISMATCH: a load's data for {SRCREG, DSTREG}'s halves %b, by its mask %b (%b; register %0d, valid %b, copies %b)", p2i_ldq_new,
               p2i_ldq_old, pend_load_mask, load_wb_fwd_ix, load_wb_fwd_v, load_wb_fwd_vc);
    for (int k = 0; k < 4; k++) if (p2i_ldq_old[k]) p2i_ldq_n[k] <= p2i_ldq_n[k] + 1;
end
final $display("[data_unit] ldeq coverage: clocks with a load's data for DSTREG, registers 0-3 %0d, 4-7 %0d, for SRCREG %0d and %0d", p2i_ldq_n[0], p2i_ldq_n[1],
               p2i_ldq_n[2], p2i_ldq_n[3]);
// synthesis translate_on
// (shnpl, timing only, 2026-12-17: the shifter's halves take the inverse of pl_*, kept; with pl_* itself synthesis made them
// through rsb_*, one gate and one wire more. +p2i_shreg_break=3: the upper half of DSTREG misses the plain load's data)
`ifndef P2I_CORE_FAST                                      // (oprsh: the Fast core's shifter takes rsb_*)
`Z486_KEEP_NODE wire npl_dst_lo = !(ldv_dst && ldq_dst_lo);                                  // (ldeq)
`Z486_KEEP_NODE wire npl_dst_hi = !(ldv_dst && ldq_dst_hi) || (shreg_break_sim == 2'd3);
`Z486_KEEP_NODE wire npl_src_lo = !(ldv_src && ldq_src_lo);
`Z486_KEEP_NODE wire npl_src_hi = !(ldv_src && ldq_src_hi);
`endif
`Z486_KEEP_NODE wire [31:0] rsb_dst_lo = (ldv_dst && ldq_dst_lo) ? load_wb_forward_data : rg_dst_lo;
`Z486_KEEP_NODE wire [31:0] rsb_dst_hi = (ldv_dst && ldq_dst_hi) ? load_wb_forward_data : rg_dst_hi;
`Z486_KEEP_NODE wire [31:0] rsb_src_lo = (ldv_src && ldq_src_lo) ? load_wb_forward_data : rg_src_lo;
`Z486_KEEP_NODE wire [31:0] rsb_src_hi = (ldv_src && ldq_src_hi) ? load_wb_forward_data : rg_src_hi;
wire [4:0]  rsl_brk    = (oprlast_break_sim == 3'd4) ? 5'b01111 : 5'b11111;
wire [4:0]  rsl_dst_lo = opr_lanes({1'b0, dst_reg_sel_r[1:0]}, 2'd2) & rsl_brk;
wire [4:0]  rsl_dst_hi = opr_lanes({1'b1, dst_reg_sel_r[1:0]}, 2'd2) & rsl_brk;
wire [4:0]  rsl_src_lo = opr_lanes({1'b0, src_reg_sel_r[1:0]}, 2'd2) & rsl_brk;
wire [4:0]  rsl_src_hi = opr_lanes({1'b1, src_reg_sel_r[1:0]}, 2'd2) & rsl_brk;
// (shreg) where OPR_R's bytes go in the shifter's halves, {bytes 3-2, byte 1, byte 0}, registered: the pending load's register is
// compared with those of the instruction that issues, in the clock of that issue (the only clock that sets pend_mem_mask_r).
// Byte 1 takes OPR_R's byte 0 behind a load to AH..BH. Check "P2I SHREG" (simulation): opr_lanes. +p2i_shreg_break=N (simulation
// only, broken versions for it): 1, a byte load to AH..BH goes to byte 0; 2, DSTREG's upper half (ESP..EDI) misses the load.
// synthesis translate_off
initial if (!$value$plusargs("p2i_shreg_break=%d", shreg_break_sim)) shreg_break_sim = 2'd0;
// synthesis translate_on
`ifndef P2I_CORE_FAST
`Z486_KEEP reg [2:0] pmr_dst_lo, pmr_dst_hi, pmr_src_lo, pmr_src_hi;
wire        pmn_set = recipe_rni && (recipe_state.commit_sel == RECIPE_COMMIT_MEM);
wire        pmn_bhi = (op_size == 2'd0) && dst_reg_sel_r[2] && (shreg_break_sim != 2'd1);
wire [2:0]  pmn_idx = (op_size == 2'd0) ? {1'b0, dst_reg_sel_r[1:0]} : dst_reg_sel_r;
wire [2:0]  pmn_by  = {op_size[1], (op_size != 2'd0) || pmn_bhi, !pmn_bhi};
`Z486_KEEP_NODE wire [2:0] pmn_dst_lo = {3{pmn_set && (pmn_idx == {1'b0, next_instr.dst_reg_sel[1:0]})}} & pmn_by;
`Z486_KEEP_NODE wire [2:0] pmn_dst_hi = {3{pmn_set && (pmn_idx == {1'b1, next_instr.dst_reg_sel[1:0]}) && (shreg_break_sim != 2'd2)}} & pmn_by;
`Z486_KEEP_NODE wire [2:0] pmn_src_lo = {3{pmn_set && (pmn_idx == {1'b0, next_instr.src_reg_sel[1:0]})}} & pmn_by;
`Z486_KEEP_NODE wire [2:0] pmn_src_hi = {3{pmn_set && (pmn_idx == {1'b1, next_instr.src_reg_sel[1:0]})}} & pmn_by;
always_ff @(posedge clk)
    if (!reset_n)
        {pmr_dst_lo, pmr_dst_hi, pmr_src_lo, pmr_src_hi} <= 12'd0;
    else if (pipeline_advance)
        {pmr_dst_lo, pmr_dst_hi, pmr_src_lo, pmr_src_hi} <= {12{exec && instr_start && !recipe_commit_cancel}} &
                                                            {pmn_dst_lo, pmn_dst_hi, pmn_src_lo, pmn_src_hi};
wire [2:0]  pmr_brk = (oprlast_break_sim == 3'd4) ? 3'b011 : 3'b111;
`Z486_KEEP_NODE wire [7:0] opr_b1 = opl_bhi ? opr_r[7:0] : opr_r[15:8];       // OPR_R's byte for a byte 1
function automatic logic [31:0] sh_put(input logic [2:0] by, input logic [31:0] opr, input logic [7:0] ob1, input logic npl,
                                       input logic [31:0] ld, input logic [31:0] rg);
    sh_put = {by[2] ? opr[31:16] : npl ? rg[31:16] : ld[31:16], by[1] ? ob1 : npl ? rg[15:8] : ld[15:8],
              by[0] ? opr[7:0] : npl ? rg[7:0] : ld[7:0]};
endfunction
`endif
`ifdef P2I_CORE_FAST
// P2i Lab (oprsh, 2026-12-20): without OPR_R (hardwired_control.sv oprsh_wait: no shift executes beside a routine load's data); the same
// halves as the operand trees' (rsb_*)
wire [31:0] shvw_dst_lo = rsb_dst_lo;
wire [31:0] shvw_dst_hi = (shreg_break_sim == 2'd3) ? rg_dst_hi : rsb_dst_hi;
wire [31:0] shvw_src_lo = rsb_src_lo;
wire [31:0] shvw_src_hi = rsb_src_hi;
`else
`Z486_KEEP_NODE wire [31:0] shvw_dst_lo = sh_put(pmr_dst_lo & pmr_brk, opr_r, opr_b1, npl_dst_lo, load_wb_forward_data, rg_dst_lo);
`Z486_KEEP_NODE wire [31:0] shvw_dst_hi = sh_put(pmr_dst_hi & pmr_brk, opr_r, opr_b1, npl_dst_hi, load_wb_forward_data, rg_dst_hi);
`Z486_KEEP_NODE wire [31:0] shvw_src_lo = sh_put(pmr_src_lo & pmr_brk, opr_r, opr_b1, npl_src_lo, load_wb_forward_data, rg_src_lo);
`Z486_KEEP_NODE wire [31:0] shvw_src_hi = sh_put(pmr_src_hi & pmr_brk, opr_r, opr_b1, npl_src_hi, load_wb_forward_data, rg_src_hi);
`endif
`ifndef P2I_CORE_FAST
// synthesis translate_off
function automatic logic [2:0] p2i_lan3(input logic [4:0] l);           // {bytes 3-2, byte 1 (from either byte), byte 0}
    p2i_lan3 = {l[4], l[3] || l[2], l[0]};
endfunction
longint p2i_shreg_n = 0, p2i_shreg_b = 0;
always @(posedge clk) if (reset_n) begin
    if (({pmr_dst_lo, pmr_dst_hi, pmr_src_lo, pmr_src_hi} !==
         {p2i_lan3(opr_lanes({1'b0, dst_reg_sel_r[1:0]}, 2'd2)), p2i_lan3(opr_lanes({1'b1, dst_reg_sel_r[1:0]}, 2'd2)),
          p2i_lan3(opr_lanes({1'b0, src_reg_sel_r[1:0]}, 2'd2)), p2i_lan3(opr_lanes({1'b1, src_reg_sel_r[1:0]}, 2'd2))}) &&
        (oprlast_break_sim == 3'd0))
        $fatal(1, "P2I SHREG MISMATCH: bytes %b %b %b %b, from the mask %b mode %0d registers %0d %0d", pmr_dst_lo, pmr_dst_hi,
               pmr_src_lo, pmr_src_hi, pend_mem_mask_r, recipe_memory_mode, dst_reg_sel_r, src_reg_sel_r);
    if (|{pmr_dst_lo, pmr_dst_hi, pmr_src_lo, pmr_src_hi}) p2i_shreg_n <= p2i_shreg_n + 1;
    if (|{pmr_dst_lo, pmr_src_lo} && opl_bhi) p2i_shreg_b <= p2i_shreg_b + 1;
end
final $display("[data_unit] shreg coverage: clocks in which the instruction reads the register of the load just ahead %0d, AH..BH %0d",
               p2i_shreg_n, p2i_shreg_b);
// synthesis translate_on
`endif
function automatic logic [31:0] shvw_format(input logic [31:0] lo, input logic [31:0] hi,
                                            input logic r2, input logic [1:0] s);
    if (s == 2'd0)
        shvw_format = {24'd0, r2 ? lo[15:8] : lo[7:0]};
    else if (s == 2'd1)
        shvw_format = {16'd0, r2 ? hi[15:0] : lo[15:0]};
    else
        shvw_format = r2 ? hi : lo;
endfunction
// +p2i_rshare_break=N (simulation, the checks must see it): 1, a byte read of AH..BH for the ALU takes the low byte; 2, a
// captured register without the delay-slot write.
logic [1:0] rshare_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_rshare_break=%d", rshare_break_sim)) rshare_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (pmeq, timing only, both cores, 2026-12-24): WHICH BYTES OF AN OPERAND COME FROM OPR_R (oprlast, above: a routine load that ended with the
// instruction before) took five gates from the load's mask, in front of the operand and of the address that a word makes of it: the register's bit was
// picked out of the mask, twice for a byte, then the bytes, then one of four operands in turn. SRCREG and DSTREG are compared with the load's register
// a clock before (pmq_*, loaded with the mask: only an issue sets it, and it brings the two numbers). For a register that the word names, the mask's two
// halves are picked first and go into the bytes' gate; the operands' lanes are gated there and ORed. Check "P2I PMEQ" (simulation): the former lanes in
// every clock. +p2i_pmeq_break=N (simulation only, broken versions for it): 1, SRCREG's number is compared without its bit 2; 2, a byte of AH..BH is
// looked for at SP to DI; 3, a word's own register misses the mask's upper half.
logic [1:0] pmeq_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pmeq_break=%d", pmeq_break_sim)) pmeq_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP reg pmq_src_w, pmq_src_b, pmq_dst_w, pmq_dst_b;                       // the load's register is SRCREG's, DSTREG's: read as a word or more, as a byte
wire [3:0]  opl_m = {opl_b1, opl_d, opl_wd, opl_bhi};
// opr_lanes with the mask's bit already picked: for a word or more (pw), for a byte (pb); r2: the number's bit 2
function automatic logic [4:0] opr_lan2(input logic pw, input logic pb, input logic r2, input logic [1:0] size, input logic [3:0] m);
    logic pm, hi;
    begin
        pm = (size == 2'd0) ? pb : pw;
        hi = (size == 2'd0) && r2;
        opr_lan2 = {pm && size[1] && m[2], pm && (size != 2'd0) && m[1], pm && (size != 2'd0) && m[0],
                    pm && hi && m[1] && !m[3], pm && (hi ? (m[0] || (m[3] && m[1])) : !m[0])};
    end
endfunction
// (oprlast: without OPR_R; rl_*: where its bytes go)
wire [31:0] rs_alu_dst = shvw_format(rsb_dst_lo, rsb_dst_hi, dst_reg_sel_r[2], op_size_rd);       // the ALU source
wire [31:0] rs_alu_src = shvw_format(rsb_src_lo, rsb_src_hi,
                                     src_reg_sel_r[2] && !((rshare_break_sim == 2'd1) && (op_size_rd == 2'd0)),
                                     op_size_rd);
wire [31:0] rs_src_dst = shvw_format(rsb_dst_lo, rsb_dst_hi, dst_reg_sel_r[2], srcreg_size_src);  // the source field
wire [31:0] rs_src_src = shvw_format(rsb_src_lo, rsb_src_hi, src_reg_sel_r[2], op_size_src);
wire [4:0]  rl_alu_dst = opr_lan2(pmq_dst_w, pmq_dst_b, dst_reg_sel_r[2], op_size_rd, opl_m);                 // (pmeq)
wire [4:0]  rl_alu_src = opr_lan2(pmq_src_w, pmq_src_b, src_reg_sel_r[2], op_size_rd, opl_m);
wire [4:0]  rl_src_dst = (oprlast_break_sim == 3'd3) ? 5'd0 : opr_lan2(pmq_dst_w, pmq_dst_b, dst_reg_sel_r[2], srcreg_size_src, opl_m);
wire [4:0]  rl_src_src = opr_lan2(pmq_src_w, pmq_src_b, src_reg_sel_r[2], op_size_src, opl_m);
wire [31:0] rs_op_src  = opr_put(shvw_format(rsb_src_lo, rsb_src_hi, src_reg_sel_r[2], op_size),
                                 opr_lan2(pmq_src_w, pmq_src_b, src_reg_sel_r[2], op_size, opl_m));   // the shift count (pmeq)
// The registers that the microcode names itself. The ALU source: codes 0-7, a dword. The source field: 0-7 and eCX (31h), a
// dword; eAX_AL (28h) and eDX_AH (2Ah: AH for a byte, then DX or EDX) at the operand size; IRF (39h): COUNTR's register, a
// word or a dword. The low three bits of every code but IRF's are the register.
// P2i Lab (alucpy, timing only, 2026-12-20): the same for the second operand as srccpy and sstree do for the first one: the field in registers
// of its own beside the word, and the register that it names (af_val) enters the operand's last gate, not the tree of the other sources.
// Checks "P2I ALUCPY", "P2I ALUSRC". +p2i_alucpy_break=N (simulation only, broken versions for them): 1, the index's bit 2 lost; 2, the
// tree's bit 0 inverted.
logic [1:0] alucpy_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_alucpy_break=%d", alucpy_break_sim)) alucpy_break_sim = 2'd0;
always @(posedge clk)
    if (reset_n && exec && ({af_ix, af_tree} !== {alu_source_live[2:0], alu_source_live}))
        $fatal(1, "P2I ALUCPY MISMATCH: ALU source %02x, its copies %0d and %02x", alu_source_live, af_ix, af_tree);
// synthesis translate_on
wire [2:0]  af_ix    = alu_ix & {alucpy_break_sim != 2'd1, 2'b11};
wire [5:0]  af_tree  = alu_tree ^ {5'd0, alucpy_break_sim == 2'd2};
wire        af_is    = (af_tree[5:3] == 3'd0);
wire [31:0] af_val   = gpr_ld(af_ix);
`Z486_KEEP_NODE wire pma_lo = pend_mem_mask_r[{1'b0, af_ix[1:0]}];                                                           // (pmeq)
`Z486_KEEP_NODE wire pma_hi = pend_mem_mask_r[{1'b1, af_ix[1:0]}] && (pmeq_break_sim != 2'd3);
wire [4:0]  af_lanes = opr_lan2(af_ix[2] ? pma_hi : pma_lo, 1'b0, 1'b0, 2'd2, opl_m);
// P2i Lab (srcsel, timing only, 2026-12-17): the first operand, as alusrc below does for the second one. What the source field is comes
// decoded beside the word (src_pre). The registers that the instruction names are put to their size and gated in one LUT each
// (ss_src, ss_dst); the multiplier's and divider's result, the register that the word names itself (sf_val) and the former
// selection of everything else (0 for all of these) make ss_rest; one LUT per bit ORs the three and takes OPR_R's bytes. Checks
// "P2I SRCSEL" and OPRLAST (simulation). +p2i_srcsel_break=N (simulation only, broken versions for them): 1, no DSTREG; 2, the register
// named by COUNTR is the one of the field's own bits; 3, AH is taken from AL.
logic [1:0] srcsel_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_srcsel_break=%d", srcsel_break_sim)) srcsel_break_sim = 2'd0;
// synthesis translate_on
wire        sf_irf   = src_pre[2] && (srcsel_break_sim != 2'd2);
wire        sf_ah    = src_pre[1] && (op_size_src == 2'd0) && (srcsel_break_sim != 2'd3);
// P2i Lab (srccpy): the index and the tree's select from their own copies of the field. Check "P2I SRCCPY" (simulation).
// +p2i_srccpy_break=N (simulation only, broken versions for it): 1, the index's bit 2 lost; 2, the tree's first select inverted.
logic [1:0] srccpy_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_srccpy_break=%d", srccpy_break_sim)) srccpy_break_sim = 2'd0;
always @(posedge clk)
    if (reset_n && exec && ({src_ix & {srccpy_break_sim != 2'd1, 2'b11}, src_tree ^ {27'd0, srccpy_break_sim == 2'd2}} !==
                            {(source_live == SRC_IRF) ? countr[2:0] : source_live[2:0], src_tn_predecode(source_live)}))       // (irfix, srcoh)
        $fatal(1, "P2I SRCCPY MISMATCH: source %02x, its copies %0d and %07x", source_live, src_ix, src_tree);
// synthesis translate_on
// P2i Lab (irfix, timing only, 2026-12-20): which register the word's source field names stood one gate (and the wires to 32 bits) in front
// of the register file's read: COUNTR for PUSHA's and the state saves' words, AL's register for AH. COUNTR's low bits are known a clock
// before: of the words that name a register by it, only PUSHA's run directly behind one that writes it, and that one takes 1 off
// (ucode_rom.sv loads the copy of the field with them); AH is read beside. Checks "P2I SRCCPY", "P2I SRCSEL". +p2i_irfix_break=N
// (simulation only, broken versions for them): 1, the 1 is not taken off; 2, AH is read from AL.
logic [1:0] irfix_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_irfix_break=%d", irfix_break_sim)) irfix_break_sim = 2'd0;
// synthesis translate_on
assign      irf_ix   = countr[2:0] - {2'd0, (aluop == ALUJMP_DECNTR) && (irfix_break_sim != 2'd1)};
wire [2:0]  sf_idx   = src_ix & {srccpy_break_sim != 2'd1, 2'b11};
wire        sf_dw    = src_pre[0] || op_size_src[1];
wire        sf_by    = !sf_dw && !sf_irf && (op_size_src == 2'd0);
wire [31:0] sf_rd    = gpr_ld(sf_idx);
wire [31:0] sf_rda   = gpr_ld(3'd0);                                                                                       // (irfix: AH's)
wire [31:0] sf_val   = {sf_dw ? sf_rd[31:16] : 16'd0, sf_by ? 8'd0 : sf_rd[15:8],
                        sf_ah ? ((irfix_break_sim == 2'd2) ? sf_rda[7:0] : sf_rda[15:8]) : sf_rd[7:0]};
`Z486_KEEP_NODE wire pms_lo = pend_mem_mask_r[{1'b0, sf_idx[1:0]}];                                                          // (pmeq)
`Z486_KEEP_NODE wire pms_hi = pend_mem_mask_r[{1'b1, sf_idx[1:0]}] && (pmeq_break_sim != 2'd3);
wire [4:0]  sf_lrg   = opr_lan2(sf_idx[2] ? pms_hi : pms_lo, pms_lo, sf_idx[2], sf_dw ? 2'd2 : sf_by ? 2'd0 : 2'd1, opl_m);
wire [4:0]  sf_lah   = opr_lan2(1'b0, pend_mem_mask_r[0], 1'b1, 2'd0, opl_m);                                                 // (irfix: AH's)
wire [4:0]  sf_lanes = sf_ah ? sf_lah : sf_lrg;
// The writes that land on this edge (a deferred shift, then the delay-slot write) merged into register idx, read through
// its EX view: the value the register has after the edge, for the two readers that capture one ahead.
function automatic logic [31:0] read_gpr_commits(input logic [2:0] idx, input logic [31:0] ex);
    logic [31:0] v;
    begin
        v = ex;
        // if/else, not case: Quartus 17 fails elaborating this case in a function
        if (recipe_shift_write.valid && (recipe_shift_widx == idx)) begin
            if (recipe_shift_write.size == 2'd0)
                v = recipe_shift_write.dst[2] ? {v[31:16], recipe_shift_data[7:0], v[7:0]}
                                              : {v[31:8], recipe_shift_data[7:0]};
            else if (recipe_shift_write.size == 2'd1)
                v = {v[31:16], recipe_shift_data[15:0]};
            else
                v = recipe_shift_data;
        end
        if (dly_gpr_forward.valid && (dly_gpr_forward.dst == idx) && (rshare_break_sim != 2'd2)) begin
            if (dly_gpr_forward.mode == EA_FWD_BLO)
                v = {v[31:8], dly_gpr_forward.data[7:0]};
            else if (dly_gpr_forward.mode == EA_FWD_BHI)
                v = {v[31:16], dly_gpr_forward.data[7:0], v[7:0]};
            else if (dly_gpr_forward.mode == EA_FWD_W)
                v = {v[31:16], dly_gpr_forward.data[15:0]};
            else
                v = dly_gpr_forward.data;
        end
        read_gpr_commits = v;
    end
endfunction

// synthesis translate_off
// The reference of the checks: the same merges formed for every register (the capture view).
logic [31:0] gpr_capture_view [0:7];
always_comb begin
    logic [31:0] captured;
    for (int r = 0; r < 8; r++) begin
        captured = gpr_ex_view[r];
        if (pend_shift_mask[r]) begin
            if (recipe_shift_write.size == 2'd0)
                captured = recipe_shift_write.dst[2]
                    ? {captured[31:16], recipe_shift_data[7:0], captured[7:0]}
                    : {captured[31:8], recipe_shift_data[7:0]};
            else if (recipe_shift_write.size == 2'd1)
                captured = {captured[31:16], recipe_shift_data[15:0]};
            else
                captured = recipe_shift_data;
        end
        if (pend_dly_mask[r])
            case (dly_gpr_forward.mode)
                EA_FWD_BLO: captured = {captured[31:8], dly_gpr_forward.data[7:0]};
                EA_FWD_BHI: captured = {captured[31:16], dly_gpr_forward.data[7:0], captured[7:0]};
                EA_FWD_W:   captured = {captured[31:16], dly_gpr_forward.data[15:0]};
                default:    captured = dly_gpr_forward.data;
            endcase
        gpr_capture_view[r] = captured;
    end
end
// synthesis translate_on

// An EX operand read, formatted to its size.
// The register is selected first and the plain-load WB and ROM-load commit
// are applied by index, as for the EA view, so a variable DSTREG/SRCREG read
// does not put the forwarding masks in front of its eight-way select.
function automatic logic [31:0] read_gpr_load_forwarded(
    input logic [2:0] reg_sel,
    input logic [1:0] size
);
    logic [31:0] merged;
    logic [2:0]  idx;
    begin
        idx = (size == 2'd0) ? {1'b0, reg_sel[1:0]} : reg_sel;
        merged = pend_load_mask[idx] ? load_wb_forward_data
                                     : read_gpr_value(idx, 2'd2);
        // if/else, not case: Quartus 17 fails elaborating this case in a function
        if (pend_mem_mask[idx]) begin
            if (recipe_memory_mode == EA_FWD_BLO)
                merged = {merged[31:8], opr_r[7:0]};
            else if (recipe_memory_mode == EA_FWD_BHI)
                merged = {merged[31:16], opr_r[7:0], merged[7:0]};
            else if (recipe_memory_mode == EA_FWD_W)
                merged = {merged[31:16], opr_r[15:0]};
            else
                merged = opr_r;
        end
        if (size == 2'd0)
            read_gpr_load_forwarded = reg_sel[2] ? {24'd0, merged[15:8]}
                                                 : {24'd0, merged[7:0]};
        else if (size == 2'd1)
            read_gpr_load_forwarded = {16'd0, merged[15:0]};
        else
            read_gpr_load_forwarded = merged;
    end
endfunction

// synthesis translate_off
always_ff @(posedge clk)
    if (reset_n)
        for (int r = 0; r < 8; r++)
            if (read_gpr_load_forwarded(3'(r), 2'd2) !== gpr_ex_view[r])
                $fatal(1, "EX GPR READ MISMATCH: r%0d", r);
// synthesis translate_on

// Every late GPR write landing on this edge (any direct-load WB included).
assign pend_write_mask = pend_dly_mask | pend_shift_mask |
                         ({8{load_wb_valid}} & load_wb_woh);           // (splitw)
// synthesis translate_off
always @(posedge clk)
    if (reset_n && load_wb_valid && (load_wb_woh !== ((load_wb_noreg && !load_wb_is_alu) ? 8'h00 : (8'h01 << load_wb_widx))))      // (dl)
        $fatal(1, "P2I SPLITW MISMATCH: %02x for register %0d, size %0d", load_wb_woh, load_wb_dst, load_wb_size);
// synthesis translate_on

// A shift operand captured one cycle ahead (SHIFT2 SRCREG): a deferred shift
// or delay-slot write landing on the capture edge must be seen, as for a
// partial load's merge base.
// P2i Lab (rshare): SRCREG's halves, then the writes landing on this edge.
// P2i Lab (capsz, timing only, both cores, 2026-12-25): THAT REGISTER'S NUMBER READY. Bit 2 of its number (0 for a byte: AH to BH are the upper halves of registers 0 to 3) stood behind the operand's width, a
// register with 290 readers all over this unit: 1.8 ns of way and a gate in front of six more (-4.86 ns at 110 MHz; a copy of the width for it alone gained nothing in two compiles). The bit is a register
// of its own now, loaded whenever the width is, from the same two: the number and the width of an instruction that issues, or the number held here and the width that the word in EX leaves. The same number in
// every clock: checks "P2I CAPSZ" and the capture's own (below). +p2i_capsz_break (simulation only, a broken version for them): an instruction that issues does not load it.
logic capsz_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_capsz_break")) capsz_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire cap_hi_e = src_reg_sel_r[2] && (opsz_exec != 2'd0);
`Z486_KEEP_NODE wire cap_hi_d = (opsz_iss && !capsz_break_sim) ? (next_instr.src_reg_sel[2] && (next_instr.operand_size != 2'd0)) : cap_hi_e;
`Z486_KEEP reg       cap_hi_r = 1'b0;
always_ff @(posedge clk)
    if (!reset_n)
        cap_hi_r <= 1'b0;
    else if (opsz_ce)
        cap_hi_r <= cap_hi_d;
// synthesis translate_off
logic   p2i_csz_on = 1'b0;                                                       // from the first instruction on: a restored state of the simulation does not hold the register
longint p2i_csz_n [0:2] = '{default: 0};
always @(posedge clk) begin
    p2i_csz_on <= reset_n && (p2i_csz_on || instr_start);
    if (reset_n && p2i_csz_on) begin
        if (cap_hi_r !== (src_reg_sel_r[2] && (op_size != 2'd0)))
            $fatal(1, "P2I CAPSZ MISMATCH: the shifter's source register is %0d with a width of %0d, bit 2 of its number stands as %b", src_reg_sel_r, op_size, cap_hi_r);
        if (cap_hi_r)                                         p2i_csz_n[0] <= p2i_csz_n[0] + 1;
        if (src_reg_sel_r[2] && !cap_hi_r)                    p2i_csz_n[1] <= p2i_csz_n[1] + 1;
        if (opsz_ce && !opsz_iss && (cap_hi_d != cap_hi_r))   p2i_csz_n[2] <= p2i_csz_n[2] + 1;
    end
end
final $display("[data_unit] capsz coverage: clocks with registers 4 to 7 there %0d, with AH to BH %0d; changes by a word's own width %0d", p2i_csz_n[0], p2i_csz_n[1], p2i_csz_n[2]);
// synthesis translate_on
wire [2:0]  cap_src_idx = {cap_hi_r, src_reg_sel_r[1:0]};
wire [31:0] cap_src     = read_gpr_commits(cap_src_idx,                                                  // (oprlast)
                                           opr_put(cap_src_idx[2] ? rsb_src_hi : rsb_src_lo, opr_lanes(cap_src_idx, 2'd2)));
wire [31:0] cap_src_value = (op_size == 2'd0) ? {24'd0, src_reg_sel_r[2] ? cap_src[15:8] : cap_src[7:0]} :
                            (op_size == 2'd1) ? {16'd0, cap_src[15:0]} : cap_src;
// synthesis translate_off
function automatic logic [31:0] read_gpr_capture(
    input logic [2:0] reg_sel,
    input logic [1:0] size
);
    logic [31:0] merged;
    begin
        merged = gpr_capture_view[(size == 2'd0) ? {1'b0, reg_sel[1:0]} : reg_sel];
        if (size == 2'd0)
            read_gpr_capture = reg_sel[2] ? {24'd0, merged[15:8]}
                                          : {24'd0, merged[7:0]};
        else if (size == 2'd1)
            read_gpr_capture = {16'd0, merged[15:0]};
        else
            read_gpr_capture = merged;
    end
endfunction
// synthesis translate_on

// A D2 base/index read through the EA view: the delay-slot write, else a
// deferred shift, else plain-load WB data, merged at its width into the
// register. The register is selected first and the pending writes' targets
// are compared with the index alongside, so the forwarding decode does not
// sit in front of the eight-way register select.
// P2i Lab (eafwd, timing only, 2026-12-17): made by ea_fwd (at the end of this file), one AND-OR of the sources themselves with
// selects from registers: SIGMA and OPR_R passed the delay slot's source select, its merge, and the select of the writer, four
// LUTs in front of the address's scale and sum. read_ea_gpr is what it was. +p2i_eafwd_break=N (simulation only, broken versions
// for the check "EA GPR READ MISMATCH"): 1, a write of AH..BH takes the source's bits 15-8; 2, a word or dword of OPR_R misses
// byte 1; 3, a shift of AH..BH writes the low byte.
logic [1:0] eafwd_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_eafwd_break=%d", eafwd_break_sim)) eafwd_break_sim = 2'd0;
function automatic logic [31:0] read_ea_gpr(
    input logic       valid,
    input logic [2:0] idx
);
    logic [31:0] current, dly_value, shift_value;
    logic        dly_hit, shift_hit, load_hit;
    begin
        current = read_gpr_value(idx, 2'd2);
        dly_hit   = dly_gpr_forward.valid && (dly_gpr_forward.dst == idx);
        shift_hit = recipe_shift_write.valid && (recipe_shift_widx == idx);
        load_hit  = pend_load_mask[idx];
        // if/else, not case: Quartus 17 fails elaborating this case in a function
        if (dly_gpr_forward.mode == EA_FWD_BLO)
            dly_value = {current[31:8], dly_gpr_forward.data[7:0]};
        else if (dly_gpr_forward.mode == EA_FWD_BHI)
            dly_value = {current[31:16], dly_gpr_forward.data[7:0], current[7:0]};
        else if (dly_gpr_forward.mode == EA_FWD_W)
            dly_value = {current[31:16], dly_gpr_forward.data[15:0]};
        else
            dly_value = dly_gpr_forward.data;
        if (recipe_shift_write.size == 2'd0)
            shift_value = recipe_shift_write.dst[2]
                ? {current[31:16], recipe_shift_data[7:0], current[7:0]}
                : {current[31:8], recipe_shift_data[7:0]};
        else if (recipe_shift_write.size == 2'd1)
            shift_value = {current[31:16], recipe_shift_data[15:0]};
        else
            shift_value = recipe_shift_data;
        read_ea_gpr = !valid    ? 32'd0 :
                      dly_hit   ? dly_value :
                      shift_hit ? shift_value :
                      load_hit  ? load_wb_forward_data : current;
    end
endfunction
always_ff @(posedge clk)
    if (reset_n && ((ea_base_value !== read_ea_gpr(ea_base.valid, ea_base.index)) ||
                    (ea_index_value !== read_ea_gpr(ea_index.valid, ea_index.index))))
        $fatal(1, "P2I EAFWD MISMATCH: base %08x, before %08x (register %0d); index %08x, before %08x (register %0d)",
               ea_base_value, read_ea_gpr(ea_base.valid, ea_base.index), ea_base.index,
               ea_index_value, read_ea_gpr(ea_index.valid, ea_index.index), ea_index.index);
// synthesis translate_on
// P2i Lab (eahit, timing only, 2026-12-17): the writers are found by one comparison each with the address's register, the
// enables of each byte in the next LUT, the sources in the third, the result in the fourth: what a delay-slot word writes comes
// predecoded (dly_w), the plain load's register encoded, and byte 1's source is chosen beside them, for both registers at once
// (AH..BH are written from byte 0). Three more LUTs stood behind it: the split's gate, the base's scale and the displacement's
// place; the gate is now in the register's own select (ea_base_sum, ea_index_sum), the scale has gone from the base (address
// unit). Checks "EA GPR READ MISMATCH", "P2I EAFWD" and "P2I EAHIT". +p2i_eahit_break=N (simulation only, broken versions for
// them): 1, the split's second clock adds the index again; 2, the plain load's register number
// without its lowest bit; 3, a double word that the delay slot writes is taken as a word.
logic [1:0] eahit_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_eahit_break=%d", eahit_break_sim)) eahit_break_sim = 2'd0;
// synthesis translate_on
wire        ea_bh   = dly_w[0] && (eafwd_break_sim != 2'd1);
wire        ea_shb  = (recipe_shift_write.size == 2'd0) && recipe_shift_write.dst[2] && (eafwd_break_sim != 2'd3);  // a shift of AH..BH
// (eabyte, timing only, 2026-12-17: byte 1's choice, from registers, is kept in a gate of its own beside the compares; it had been
// joined to the enables, which come two gates later)
`Z486_KEEP_NODE wire [7:0] ea_sg1 = ea_bh ? sigma[7:0] : sigma[15:8];
`Z486_KEEP_NODE wire [7:0] ea_op1 = ea_bh ? opr_r[7:0] : opr_r[15:8] & {8{eafwd_break_sim != 2'd2}};
`Z486_KEEP_NODE wire [7:0] ea_ct1 = ea_bh ? countr[7:0] : countr[15:8];
wire [7:0] ea_sh1 = ea_shb ? recipe_shift_data[7:0] : recipe_shift_data[15:8];
wire [31:0] ea_sg   = {sigma[31:16],  ea_sg1, sigma[7:0]};
wire [31:0] ea_op   = {opr_r[31:16],  ea_op1, opr_r[7:0]};
wire [31:0] ea_ct   = {countr[31:16], ea_ct1, countr[7:0]};
wire [31:0] ea_sh   = {recipe_shift_data[31:16], ea_sh1, recipe_shift_data[7:0]};
wire [2:0]  ea_shw  = {recipe_shift_write.size[1], (recipe_shift_write.size != 2'd0) || ea_shb, !ea_shb};   // the bytes a shift writes
wire [2:0]  ea_ldi  = {load_wb_fwd_ix[2:1], load_wb_fwd_ix[0] && (eahit_break_sim != 2'd2)};
wire [3:0]  ea_dw   = {dly_w[3] && (eahit_break_sim != 2'd3), dly_w[2:0]};
wire        ea_ldv  = load_wb_fwd_v;
// P2i Lab (eatwo, timing only, 2026-12-17): the writes on their way are two, each chosen here once for both registers of the address,
// from registers alone: what the delay slot writes (its source's select: SIGMA, OPR_R, COUNTR, all ones or zero), and an older
// instruction's write, a plain load's or else a deferred shift's. The two never wait together (an independent reading of 24 December
// found no case, a shift that a stall holds included); should they, the load goes first (gprport, below). In ea_fwd the comparisons with the register's
// number choose the bytes last, in one gate; the number passed the enables of five sources and two gates that joined them.
// Checks "EA GPR READ MISMATCH", "P2I EAFWD", "P2I EAHIT", "P2I EATWO". +p2i_eatwo_break=N (simulation only, broken versions for
// them): 1, the shift goes first; 2, a byte that the delay slot's write leaves takes the older write's; 3, all ones are read as zero.
logic [1:0] eatwo_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_eatwo_break=%d", eatwo_break_sim)) eatwo_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] ea_dlv = dly_src[1] ? (dly_src[0] ? ea_ct : ea_op) :
                                     dly_src[0] ? ea_sg : {32{dly_src[2] && (eatwo_break_sim != 2'd3)}};
wire        ea_old_ld = ea_ldv && !((eatwo_break_sim == 2'd1) && recipe_shift_write.valid);
`Z486_KEEP_NODE wire [31:0] ea_olv = ea_old_ld ? load_wb_forward_data : ea_sh;
// P2i Lab (eapar, timing only, 2026-12-20): the older write's register number was chosen first (the load's or the shift's), then compared:
// both are compared with the address's register now, and which of the two writes it is enters with them. One gate less between
// "a load writes in this clock" and every address (the worst path of fast203-s2). Checks "P2I EAFWD" and "EA GPR READ MISMATCH".
// +p2i_eapar_break=N (simulation only, broken versions for them): 1, the shift's register is looked for at the load's number;
// 2, a held shift counts beside a load's write.
logic [1:0] eapar_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_eapar_break=%d", eapar_break_sim)) eapar_break_sim = 2'd0;
// synthesis translate_on
wire [2:0]  ea_shi  = (eapar_break_sim == 2'd1) ? ea_ldi : recipe_shift_widx;
// P2i Lab (fwdown, timing only, 2026-12-23): THE ENABLES OF THE WRITES ON THEIR WAY, FOR THE SUM, IN THREE GATES FROM THE REGISTERS. The synthesis
// had put a gate more into two of these ways: "no load writes" joined to the held shift's valid bit for both registers of the address
// (vipt_load_wb_fwd_v_r > that gate > ws_s > ko_s), and the delay slot's comparison joined to its enable for the sum and the value (eq_d >
// that gate > ko_s). The shift's bytes are nodes of their own now (ea_olw), and the value has its own comparison (ea_fwd: eq_dv): nothing is left to
// share. The same functions. Checks "P2I FWDOWN", "P2I EAFWD" (simulation). +p2i_fwdown_break (simulation only, a broken version for them): the
// value's comparison looks at two bits of the register's number.
logic fwdown_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fwdown_break")) fwdown_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire [2:0] ea_olw = {3{recipe_shift_write.valid}} & ea_shw;
// synthesis translate_off
longint p2i_eatwo_n = 0, p2i_eatwo_s = 0;
always @(posedge clk) if (reset_n) begin
    if ((load_wb_fwd_v !== (|pend_load_mask)) || (load_wb_fwd_v && (pend_load_mask !== (8'h01 << load_wb_fwd_ix))))
        $fatal(1, "P2I EATWO MISMATCH: a load writes register %0d (valid %b), its select %b", load_wb_fwd_ix, load_wb_fwd_v, pend_load_mask);
    if (ea_ldv && recipe_shift_write.valid) p2i_eatwo_n <= p2i_eatwo_n + 1;
    if (ea_ldv && recipe_shift_write.valid && (recipe_shift_widx == load_wb_fwd_ix)) p2i_eatwo_s <= p2i_eatwo_s + 1;
end
final $display("[data_unit] eatwo coverage: clocks of a load's write and a held shift %0d, of the same register %0d", p2i_eatwo_n, p2i_eatwo_s);
// synthesis translate_on
// P2i Lab (eafold, timing only, 2026-12-17): what stands in a register's place in the sum: for the base the partial sum of the
// split's first clock, or the displacement of an index without a base; for the index the displacement.
// P2i Lab (easel, timing only, 2026-12-23): from registers that say so for each term and each half of it (address_unit.sv): three of the
// ten sources in one gate, all of them in the next.
wire [31:0] eb_k0 = {{16{ea_sel_b[10]}}, {16{ea_sel_b[0]}}}, eb_k1 = {{16{ea_sel_b[11]}}, {16{ea_sel_b[1]}}};
wire [31:0] eb_k2 = {{16{ea_sel_b[12]}}, {16{ea_sel_b[2]}}}, eb_k3 = {{16{ea_sel_b[13]}}, {16{ea_sel_b[3]}}};
wire [31:0] eb_k4 = {{16{ea_sel_b[14]}}, {16{ea_sel_b[4]}}}, eb_k5 = {{16{ea_sel_b[15]}}, {16{ea_sel_b[5]}}};
wire [31:0] eb_k6 = {{16{ea_sel_b[16]}}, {16{ea_sel_b[6]}}}, eb_k7 = {{16{ea_sel_b[17]}}, {16{ea_sel_b[7]}}};
wire [31:0] eb_kd = {{16{ea_sel_b[18]}}, {16{ea_sel_b[8]}}}, eb_kp = {{16{ea_sel_b[19]}}, {16{ea_sel_b[9]}}};
`Z486_KEEP_NODE wire [31:0] eb_n0 = (eb_k0 & eax) | (eb_k1 & ecx) | (eb_k2 & edx);
`Z486_KEEP_NODE wire [31:0] eb_n1 = (eb_k3 & ebx) | (eb_k4 & esp) | (eb_k5 & ebp);
`Z486_KEEP_NODE wire [31:0] eb_n2 = (eb_k6 & esi) | (eb_k7 & edi) | (eb_kd & ea_disp);
`Z486_KEEP_NODE wire [31:0] eb_cs = eb_n0 | eb_n1 | eb_n2 | (eb_kp & ea_partial);
wire [31:0] ex_k0 = {{16{ea_sel_x[9]}},  {16{ea_sel_x[0]}}}, ex_k1 = {{16{ea_sel_x[10]}}, {16{ea_sel_x[1]}}};
wire [31:0] ex_k2 = {{16{ea_sel_x[11]}}, {16{ea_sel_x[2]}}}, ex_k3 = {{16{ea_sel_x[12]}}, {16{ea_sel_x[3]}}};
wire [31:0] ex_k4 = {{16{ea_sel_x[13]}}, {16{ea_sel_x[4]}}}, ex_k5 = {{16{ea_sel_x[14]}}, {16{ea_sel_x[5]}}};
wire [31:0] ex_k6 = {{16{ea_sel_x[15]}}, {16{ea_sel_x[6]}}}, ex_k7 = {{16{ea_sel_x[16]}}, {16{ea_sel_x[7]}}};
wire [31:0] ex_kd = {{16{ea_sel_x[17]}}, {16{ea_sel_x[8]}}};
`Z486_KEEP_NODE wire [31:0] ex_n0 = (ex_k0 & eax) | (ex_k1 & ecx) | (ex_k2 & edx);
`Z486_KEEP_NODE wire [31:0] ex_n1 = (ex_k3 & ebx) | (ex_k4 & esp) | (ex_k5 & ebp);
`Z486_KEEP_NODE wire [31:0] ex_n2 = (ex_k6 & esi) | (ex_k7 & edi) | (ex_kd & ea_disp);
// P2i Lab (idxone, timing only, 2026-12-23): THE INDEX'S THREE GROUPS GO INTO THE GATE OF ITS SUM THEMSELVES (ea_fwd: cs, cs1, cs2). A gate of their own
// put them together before; the index has the scale's gate behind it, which the base has not. With the two values on their way to the register and
// their selects it is a function of seven inputs a bit, a choice between one of them and five others: this chip has such a gate, one ALM as
// the two were. Check "P2I IDXONE" (simulation). +p2i_idxone_break=N (simulation only, broken versions for it): 1, the third group is left out;
// 2, the second.
logic [1:0] idxone_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_idxone_break=%d", idxone_break_sim)) idxone_break_sim = 2'd0;
wire [31:0] ex_cs = ex_n0 | ex_n1 | ex_n2;                                       // (the former node)
// the former choice, for the check "P2I EASEL" (a three-term address counts in the split's second clock only)
wire [31:0] p2i_es_m = {{16{!ea_a16}}, 16'hFFFF};
wire [31:0] p2i_es_b = p2i_es_m & (ea_split ? ea_partial : ea_base.valid ? read_gpr_value(ea_base.index, 2'd2) : ea_index.valid ? ea_disp : 32'd0);
wire [31:0] p2i_es_x = p2i_es_m & ((ea_split || !ea_index.valid) ? ea_disp : read_gpr_value(ea_index.index, 2'd2));
logic       p2i_es_on = 1'b0;               // an instruction has entered D2 (a register with a select, or the displacement)
longint     p2i_es_n [0:3];
initial for (int k = 0; k < 4; k++) p2i_es_n[k] = 0;
always @(posedge clk) begin
    if (!reset_n) p2i_es_on <= 1'b0; else if (|ea_sel_x[8:0]) p2i_es_on <= 1'b1;
    if (reset_n && p2i_es_on && !(ea_sel_b[9] && !ea_split) && ((eb_cs !== p2i_es_b) || (ex_cs !== ((ea_sel_x[8:0] == 9'd0) ? 32'd0 : p2i_es_x))))                   // (lods3: address_unit.sv checks that LODS alone has neither)
        $fatal(1, "P2I EASEL MISMATCH: terms %08x %08x, before %08x %08x (selects %b %b, base %b %0d index %b %0d split %b)", eb_cs, ex_cs, p2i_es_b, p2i_es_x,
               ea_sel_b[9:0], ea_sel_x[8:0], ea_base.valid, ea_base.index, ea_index.valid, ea_index.index, ea_split);
    if (reset_n && ea_split && !ea_sel_b[9]) $fatal(1, "P2I EASEL MISMATCH: a split's second clock without a three-term address");
    if (reset_n && ea_split) p2i_es_n[0] <= p2i_es_n[0] + 1;
    if (reset_n && ea_sel_b[8]) p2i_es_n[1] <= p2i_es_n[1] + 1;
    if (reset_n && ea_a16 && (|ea_sel_b[7:0])) p2i_es_n[2] <= p2i_es_n[2] + 1;
end
final $display("[data_unit] easel coverage: clocks of a three-term address's sum %0d, of an index without a base %0d, of a 16-bit address with a base %0d",
               p2i_es_n[0], p2i_es_n[1], p2i_es_n[2]);
// synthesis translate_on
logic linsel2_break_sim = 1'b0;             // +p2i_linsel_break=2 (address_unit.sv)
// synthesis translate_off
integer p2i_lsb;
initial if ($value$plusargs("p2i_linsel_break=%d", p2i_lsb)) linsel2_break_sim = (p2i_lsb == 2);
// synthesis translate_on
ea_fwd ea_fwd_base (
    .valid(ea_vk[0]), .vc(ea_base.valid), .idx(ea_base_cmp), .current(read_gpr_value(ea_base.index, 2'd2)), .cs(eb_cs), .cs1(32'd0), .cs2(32'd0),
    .dly_live(dly_live), .own(dly_own), .dly_dst(dly_gpr_forward.dst), .dly_w(ea_dw), .dlv(ea_dlv), .ld_v(ea_old_ld), .ld_ix(ea_ldi), .sh_ix(ea_shi), .sh_w(ea_olw), .brk_two(eapar_break_sim == 2'd2), .olv(ea_olv),
    .hi0(ea_a16), .brk(eatwo_break_sim == 2'd2), .brk_hi(linsel2_break_sim), .brk_v(fwdown_break_sim), .value(ea_base_value), .sum(ea_base_sum));
ea_fwd ea_fwd_index (
    .valid(ea_vk[1]), .vc(ea_index.valid), .idx(ea_index_cmp), .current(read_gpr_value(ea_index.index, 2'd2)), .cs(ex_n0), .cs1(ex_n1 & {32{idxone_break_sim != 2'd2}}), .cs2(ex_n2 & {32{idxone_break_sim != 2'd1}}),
    .dly_live(dly_live), .own(dly_own), .dly_dst(dly_gpr_forward.dst), .dly_w(ea_dw), .dlv(ea_dlv), .ld_v(ea_old_ld), .ld_ix(ea_ldi), .sh_ix(ea_shi), .sh_w(ea_olw), .brk_two(eapar_break_sim == 2'd2), .olv(ea_olv),
    .hi0(ea_a16), .brk(eatwo_break_sim == 2'd2), .brk_hi(linsel2_break_sim), .brk_v(fwdown_break_sim), .value(ea_index_value), .sum(ea_index_sum));
// synthesis translate_off
// (idxone: the index's sum behind the former node)
longint p2i_ixo_n [0:3] = '{default: 0}, p2i_fwo_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (ea_index_sum !== ((ea_fwd_index.md_s & ea_dlv) | (~ea_fwd_index.md_s & ((ea_fwd_index.mo_s & ea_olv) | (~ea_fwd_index.mo_s & ex_cs)))))
        $fatal(1, "P2I IDXONE MISMATCH: the index's part of the sum %08x, its groups %08x %08x %08x (writes on their way %08x %08x)", ea_index_sum,
               ex_n0, ex_n1, ex_n2, ea_fwd_index.md_s, ea_fwd_index.mo_s);
    if ((ea_fwd_base.eq_dv !== ea_fwd_base.eq_d) || (ea_fwd_index.eq_dv !== ea_fwd_index.eq_d))
        $fatal(1, "P2I FWDOWN MISMATCH: the delay slot writes register %0d: the base's %0d is found %b, its value's %b; the index's %0d %b, %b",
               dly_gpr_forward.dst, ea_base_cmp, ea_fwd_base.eq_d, ea_fwd_base.eq_dv, ea_index_cmp, ea_fwd_index.eq_d, ea_fwd_index.eq_dv);
    if (|ea_sel_x[2:0]) p2i_ixo_n[0] <= p2i_ixo_n[0] + 1;
    if (|ea_sel_x[5:3]) p2i_ixo_n[1] <= p2i_ixo_n[1] + 1;
    if (|ea_sel_x[7:6]) p2i_ixo_n[2] <= p2i_ixo_n[2] + 1;
    if ((ea_index.valid) && ((|ea_fwd_index.md_s) || (|ea_fwd_index.mo_s))) p2i_ixo_n[3] <= p2i_ixo_n[3] + 1;
    if (|ea_fwd_base.kd_v)                          p2i_fwo_n[0] <= p2i_fwo_n[0] + 1;
    if (|ea_fwd_index.kd_v)                         p2i_fwo_n[1] <= p2i_fwo_n[1] + 1;
    if ((|ea_fwd_base.ws) || (|ea_fwd_index.ws))    p2i_fwo_n[2] <= p2i_fwo_n[2] + 1;
end
final $display("[data_unit] fwdown coverage: clocks with the delay slot's write on its way to the base %0d, to the index %0d, with a held shift's %0d",
               p2i_fwo_n[0], p2i_fwo_n[1], p2i_fwo_n[2]);
final $display("[data_unit] idxone coverage: clocks with an index of the first group %0d, of the second %0d, of the third %0d; with a write on its way to it %0d",
               p2i_ixo_n[0], p2i_ixo_n[1], p2i_ixo_n[2], p2i_ixo_n[3]);
longint p2i_eahit_n = 0, p2i_eahit_w = 0;
wire [7:0] p2i_eahit_m = pend_dly_mask | pend_shift_mask | pend_load_mask;
wire [31:0] p2i_eam = {{16{!ea_a16}}, 16'hFFFF};       // (linsel)
always @(posedge clk)
    if (reset_n && p2i_es_on) begin                                           // (from the first address behind a reset on: the selects are cleared then, the terms not)
        if ((ea_sel_b[9] && !ea_split) || (!instr_start && (dly_own !== dly_live))) ;      // (easel: a three-term address's first clock: nobody reads the sums; slotown: no issue)
        else if (!ea_split ? ((ea_base_sum !== (p2i_eam & (ea_base.valid ? ea_base_value : ea_index.valid ? ea_disp : 32'd0))) ||      // (eafold)
                         (ea_index_sum !== (p2i_eam & (ea_index.valid ? ea_index_value : (ea_sel_x[8:0] == 9'd0) ? 32'd0 : ea_disp))))                 // (lods3)
                      : (((ea_base_sum !== (p2i_eam & ea_partial)) && !(ea_base.valid && p2i_eahit_m[ea_base.index])) ||
                         ((ea_index_sum !== (p2i_eam & ea_disp)) && !(ea_index.valid && p2i_eahit_m[ea_index.index]))))
            $fatal(1, "P2I EAHIT MISMATCH: terms %08x %08x, the registers %08x %08x, split %b partial %08x", ea_base_sum, ea_index_sum,
                   ea_base_value, ea_index_value, ea_split, ea_partial);
        if (ea_split) p2i_eahit_n <= p2i_eahit_n + 1;
        if (ea_split && ((ea_base.valid && p2i_eahit_m[ea_base.index]) || (ea_index.valid && p2i_eahit_m[ea_index.index]))) p2i_eahit_w <= p2i_eahit_w + 1;
    end
final $display("[data_unit] eahit coverage: clocks of a split address %0d, one of its registers written in %0d", p2i_eahit_n, p2i_eahit_w);
// synthesis translate_on

// synthesis translate_off
// Reference: the EA view formed per register, then selected.
function automatic logic [31:0] ref_ea_gpr(
    input logic       valid,
    input logic [2:0] idx
);
    logic [31:0] view [0:7];
    logic [31:0] current, dly_value, shift_value;
    begin
        for (int r = 0; r < 8; r++) begin
            current = read_gpr_value(3'(r), 2'd2);
            case (dly_gpr_forward.mode)
                EA_FWD_BLO: dly_value = {current[31:8], dly_gpr_forward.data[7:0]};
                EA_FWD_BHI: dly_value = {current[31:16], dly_gpr_forward.data[7:0], current[7:0]};
                EA_FWD_W:   dly_value = {current[31:16], dly_gpr_forward.data[15:0]};
                default:    dly_value = dly_gpr_forward.data;
            endcase
            if (recipe_shift_write.size == 2'd0)
                shift_value = recipe_shift_write.dst[2]
                    ? {current[31:16], recipe_shift_data[7:0], current[7:0]}
                    : {current[31:8], recipe_shift_data[7:0]};
            else if (recipe_shift_write.size == 2'd1)
                shift_value = {current[31:16], recipe_shift_data[15:0]};
            else
                shift_value = recipe_shift_data;
            view[r] = pend_dly_mask[r]   ? dly_value :
                      pend_shift_mask[r] ? shift_value :
                      pend_load_mask[r]  ? load_wb_forward_data : current;
        end
        ref_ea_gpr = valid ? view[idx] : 32'd0;
    end
endfunction
always_ff @(posedge clk)
    if (reset_n &&
        ((ea_base_value !== ref_ea_gpr(ea_base.valid, ea_base.index)) ||
         (ea_index_value !== ref_ea_gpr(ea_index.valid, ea_index.index))))
        $fatal(1, "EA GPR READ MISMATCH");
// synthesis translate_on

// Every direct load captures its destination's prior value before cache data
// enters WB; a byte or word load merges into it. Older writes may still land
// on this capture edge (a chained load's WB, a ROM load, a deferred shift, a
// delay-slot write), so the base comes from the capture view. M3 uses the same
// value as its private ALU destination.
wire [2:0] load_capture_widx = {load_cap_w2, load_alu_dst_capture_dst[1:0]};                             // P2i Lab (capw)
// synthesis translate_off
always @(posedge clk)
    if (reset_n && load_alu_dst_capture && (load_cap_w2 !== (load_alu_dst_capture_dst[2] && (load_alu_dst_capture_size != 2'd0))))
        $fatal(1, "P2I CAPW MISMATCH: the captured register's upper bit %b (register %0d size %0d)", load_cap_w2, load_alu_dst_capture_dst,
               load_alu_dst_capture_size);
// synthesis translate_on
// P2i Lab (capreg, timing only, 2026-12-23; the whole story: data_access.sv): the captured register's value behind this edge: the register (cr_n*: one
// gate, cr_b: with the load in front of it one more), or, byte by byte, the last of the late writes that has the byte: the delay slot, else a shift,
// else OPR_R (cr_dlw, cr_shw, cr_opw: {bytes 3-2, byte 1, byte 0}, from registers; cr_lv: its data). Check "P2I CAPREG": the former value, in every clock.
logic [2:0] capreg_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_capreg_break=%d", capreg_break_sim)) capreg_break_sim = 3'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] cr_n0  = ({32{load_cap_oh[0]}} & eax) | ({32{load_cap_oh[1]}} & ecx) | ({32{load_cap_oh[2]}} & edx);
`Z486_KEEP_NODE wire [31:0] cr_n1  = ({32{load_cap_oh[3]}} & ebx) | ({32{load_cap_oh[4]}} & esp) | ({32{load_cap_oh[5]}} & ebp);
`Z486_KEEP_NODE wire [31:0] cr_n2  = ({32{load_cap_oh[6]}} & esi) | ({32{load_cap_oh[7]}} & edi);
`Z486_KEEP_NODE wire        cr_ld  = (|(pend_load_mask & load_cap_oh)) && (capreg_break_sim != 3'd5);
wire                        cr_shb = (recipe_shift_write.size == 2'd0) && recipe_shift_write.dst[2] && (capreg_break_sim != 3'd3);       // a shift of AH..BH
// P2i Lab (ckl, timing only, 2026-12-29): is the captured register written late, by the delay slot, a shift, OPR_R: three compares, each one kept once (ck_*), and which bytes the write has,
// from registers (ckz_*). lc_kl below takes both in one gate. +p2i_ckl_break=N (simulation only, broken versions for the checks): 1, a late shift is not seen there; 2, its bytes are OPR_R's.
logic [1:0] ckl_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_ckl_break=%d", ckl_break_sim)) ckl_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire        ck_dl  = (|(pend_dly_mask & load_cap_oh2)) && (rshare_break_sim != 2'd2);
`Z486_KEEP_NODE wire        ck_sh  = |(pend_shift_mask_r & load_cap_oh2);
`Z486_KEEP_NODE wire        ck_op  = |(pend_mem_mask_r & load_cap_oh2);
wire [2:0] ckz_dl = dly_w[3:1];
wire [2:0] ckz_sh = {recipe_shift_write.size[1], (recipe_shift_write.size != 2'd0) || cr_shb, !cr_shb};
wire [2:0] ckz_op = {opl_d, opl_wd || opl_bhi, !opl_bhi};
`Z486_KEEP_NODE wire [2:0]  cr_dlw = {3{ck_dl}} & ckz_dl;
`Z486_KEEP_NODE wire [2:0]  cr_shw = {3{ck_sh}} & ckz_sh;
`Z486_KEEP_NODE wire [2:0]  cr_opw = {3{ck_op}} & ckz_op;
`Z486_KEEP_NODE wire [7:0]  cr_d1  = (dly_w[0] && (capreg_break_sim != 3'd2)) ? dly_gpr_forward.data[7:0] : dly_gpr_forward.data[15:8];
`Z486_KEEP_NODE wire [7:0]  cr_s1  = cr_shb ? recipe_shift_data[7:0] : recipe_shift_data[15:8];
`Z486_KEEP_NODE wire [7:0]  cr_o1  = opl_bhi ? opr_r[7:0] : opr_r[15:8];
`Z486_KEEP_NODE wire [31:0] cr_lv  = {cr_dlw[2] ? dly_gpr_forward.data[31:16] : cr_shw[2] ? recipe_shift_data[31:16] : opr_r[31:16],
                                      cr_dlw[1] ? cr_d1                       : cr_shw[1] ? cr_s1                    : cr_o1,
                                      cr_dlw[0] ? dly_gpr_forward.data[7:0]   : cr_shw[0] ? recipe_shift_data[7:0]   : opr_r[7:0]};
`Z486_KEEP_NODE wire [31:0] cr_b   = cr_ld ? load_wb_forward_data : (cr_n0 | cr_n1 | cr_n2);
`Z486_KEEP_NODE wire [2:0]  cr_la  = cr_dlw | cr_shw | cr_opw;
wire [31:0] cr_lm = {{16{cr_la[2]}}, {8{cr_la[1]}}, {8{cr_la[0]}}};
wire [31:0] load_capture_base = (cr_lm & cr_lv) | (~cr_lm & cr_b);                                       // P2i Lab (rshare, oprlast)
// synthesis translate_off
wire [31:0] p2i_cr_old = read_gpr_commits(load_capture_widx, opr_put(gpr_ld(load_capture_widx), opr_lanes(load_capture_widx, 2'd2)));
longint     p2i_cr_n [0:4] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (load_capture_base !== p2i_cr_old)
        $fatal(1, "P2I CAPREG MISMATCH: register %0d (%b) is %08x behind this edge, before %08x (load %b, OPR_R %b, shift %b, delay slot %b %b)", load_capture_widx,
               load_cap_oh, load_capture_base, p2i_cr_old, cr_ld, cr_opw, cr_shw, cr_dlw, dly_w);
    if (load_alu_dst_capture) begin
        p2i_cr_n[0] <= p2i_cr_n[0] + 1;
        if (cr_ld)          p2i_cr_n[1] <= p2i_cr_n[1] + 1;
        if (cr_opw != 3'd0) p2i_cr_n[2] <= p2i_cr_n[2] + 1;
        if (cr_shw != 3'd0) p2i_cr_n[3] <= p2i_cr_n[3] + 1;
        if (cr_dlw != 3'd0) p2i_cr_n[4] <= p2i_cr_n[4] + 1;
    end
end
final $display("[data_unit] capreg coverage: captures %0d, of a register that the load in front writes %0d, OPR_R %0d, a shift %0d, a delay slot %0d",
               p2i_cr_n[0], p2i_cr_n[1], p2i_cr_n[2], p2i_cr_n[3], p2i_cr_n[4]);
// synthesis translate_on
// P2i Lab (wbcap, timing only, 2026-12-18): THE LOAD'S VALUE IN ITS REGISTER'S VIEW. A direct load's dword came from the L1, was
// shifted to its first byte, extended, chosen among four sources, then put into the register's other bytes: five gates on the
// longest way of the clock. For the load in EX each byte is now one gate behind its byte of the L1's dword (the first byte, the
// second one, the high half: the operand's sizes and the register's, all registers), the sign one more; the other sources and the
// register's own bytes enter that gate as one input. Check "P2I WBCAP MISMATCH" against the former value in every capture (not for
// a load that crosses its dword in EX: it captures again when it is whole). +p2i_wbcap_break=N (simulation only, broken versions for
// it): 1, no sign; 2, AH..BH keep their old byte; 3, a byte load through memory keeps not the register's high bytes.
logic [1:0] wbcap_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_wbcap_break=%d", wbcap_break_sim)) wbcap_break_sim = 2'd0;
// synthesis translate_on
wire        lc_b   = (load_cap_msize == 2'd0);
wire        lc_w   = (load_cap_msize == 2'd1);
wire        lc_ob  = (load_alu_dst_capture_size == 2'd0);
wire        lc_od  = load_alu_dst_capture_size[1];
wire        lc_hi  = load_alu_dst_capture_dst[2];
wire        lc_sx  = load_cap_sx && (wbcap_break_sim != 2'd1);
// (hvfold: placed in the L1, way by way)
wire [7:0]  lc_b0  = load_cap_byt[7:0];
wire [7:0]  lc_b1  = load_cap_byt[15:8];
wire        lc_sg  = load_cap_byt[16];
`Z486_KEEP_NODE wire        lc_g0  = load_cap_ex && !(lc_ob && lc_hi);
`Z486_KEEP_NODE wire        lc_gb1 = load_cap_ex && !lc_ob && !lc_b;
`Z486_KEEP_NODE wire        lc_gah = load_cap_ex && lc_ob && lc_hi && (wbcap_break_sim != 2'd2);
`Z486_KEEP_NODE wire        lc_gd  = load_cap_ex && lc_od && !lc_b && !lc_w;
wire                        lc_x1  = load_cap_ex && !lc_ob && lc_b && lc_sx;
`Z486_KEEP_NODE wire        lc_x2  = load_cap_ex && lc_od && (lc_b || lc_w) && lc_sx;
// (hvfold) byte 1 is the operand's second byte, or its first one (AH..BH), or the sign, or none of these: never two of them
`Z486_KEEP_NODE wire [1:0]  lc_s1  = lc_gb1 ? 2'd1 : lc_gah ? 2'd2 : lc_x1 ? 2'd3 : 2'd0;
// (capreg) what stands beside the L1's bytes, in one gate a bit: the register's own bytes (lc_k: {bytes 3-2, byte 1, byte 0} that the operand does not write;
// lc_kl: those of a late write), and the slow path's (lc_q; AH..BH: its first byte in the second one's place, lc_qh). Byte 1 has one source more than the
// others: the register's own two are joined in front (lc_o1), so that the slow path's dword, the later one, passes one gate here in every byte, as before.
wire        lc_k3  = (wbcap_break_sim == 2'd3) && lc_ob && !load_cap_ex;
`Z486_KEEP_NODE wire [2:0]  lc_k   = {!lc_od && !lc_k3, lc_ob && (!lc_hi || ((wbcap_break_sim == 2'd2) && load_cap_ex)) && !lc_k3, lc_ob && lc_hi};
`Z486_KEEP_NODE wire [2:0]  lc_kd  = lc_k & ckz_dl;                                                       // P2i Lab (ckl): from registers
`Z486_KEEP_NODE wire [2:0]  lc_ks  = lc_k & ((ckl_break_sim == 2'd2) ? ckz_op : ckz_sh);
`Z486_KEEP_NODE wire [2:0]  lc_ko  = lc_k & ckz_op;
`Z486_KEEP_NODE wire [2:0]  lc_kl  = ({3{ck_dl}} & lc_kd) | ({3{ck_sh && (ckl_break_sim != 2'd1)}} & lc_ks) | ({3{ck_op}} & lc_ko);
// synthesis translate_off
always @(posedge clk) if (reset_n && (lc_kl !== (lc_k & (cr_dlw | cr_shw | cr_opw))))
    $fatal(1, "P2I CKL MISMATCH: bytes of a late write beside the load's %b, before %b", lc_kl, lc_k & (cr_dlw | cr_shw | cr_opw));
// synthesis translate_on
`Z486_KEEP_NODE wire [2:0]  lc_q   = {3{!load_cap_ex && !load_cap_fk[3]}} & {lc_od, !lc_ob, !(lc_ob && lc_hi)};                // (capmis: but for a fill's)
wire                        lc_qh  = !load_cap_ex && !load_cap_fk[3] && lc_ob && lc_hi && !lc_k3;
// (capmis, data_access.sv) a missing double word's bytes in the register: the first one in its own place, the second one, the first one in AH..BH, the sign
logic [1:0] capmis_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_capmis_break=%d", capmis_break_sim)) capmis_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire        lc_f0k = load_cap_fk[3] && !(lc_ob && lc_hi);
`Z486_KEEP_NODE wire [2:0]  lc_f1k = {3{load_cap_fk[3]}} & {!lc_ob && !load_cap_fk[1], lc_ob && lc_hi && !lc_k3 && (capmis_break_sim != 2'd2),
                                                            !lc_ob && load_cap_fk[1] && load_cap_fk[0]};
`Z486_KEEP_NODE wire [1:0]  lc_fhk = {2{load_cap_fk[3] && lc_od}} & {load_cap_fk[2] && (capmis_break_sim != 2'd3), !load_cap_fk[2] && load_cap_fk[0]};
// P2i Lab (tim25): the sign here is that of a byte operand (lc_f1k[0] asks load_cap_fk[1]), so it is its own bit 7, a gate and a long wire earlier than the sign of either size (bit 16). Check "P2I CAPREG".
`Z486_KEEP_NODE wire [7:0]  lc_f1  = ({8{lc_f1k[2]}} & load_cap_fil[15:8]) | ({8{lc_f1k[1]}} & load_cap_fil[7:0]) | {8{lc_f1k[0] && ((capmis_break_sim == 2'd1) ? load_cap_fil[16] : load_cap_fil[7])}};
`Z486_KEEP_NODE wire [15:0] lc_fh  = ({16{lc_fhk[1]}} & load_cap_fil[32:17]) | {16{lc_fhk[0] && load_cap_fil[16]}};
`Z486_KEEP_NODE wire [7:0]  lc_o1  = ({8{lc_kl[1]}} & cr_lv[15:8]) | ({8{lc_k[1] && !lc_kl[1]}} & cr_b[15:8]);
`Z486_KEEP_NODE wire [31:0] lc_rest = {({16{lc_kl[2]}} & cr_lv[31:16]) | ({16{lc_k[2] && !lc_kl[2]}} & cr_b[31:16]) | ({16{lc_q[2]}} & load_cap_oth[31:16]),            // (capmis)
                                       lc_o1 | ({8{lc_q[1]}} & load_cap_oth[15:8]) | ({8{lc_qh}} & load_cap_oth[7:0]) | lc_f1,
                                       ({8{lc_kl[0]}} & cr_lv[7:0])    | ({8{lc_k[0] && !lc_kl[0]}} & cr_b[7:0])    | ({8{lc_q[0]}} & load_cap_oth[7:0])};
// synthesis translate_off
wire [31:0] p2i_lc_slow = merge_load_forward(p2i_cr_old, load_cap_slow, load_alu_dst_capture_dst, load_alu_dst_capture_size);
wire [31:0] p2i_lc_rest = load_cap_ex ? {lc_od ? 16'd0 : p2i_cr_old[31:16], (lc_ob && (!lc_hi || (wbcap_break_sim == 2'd2))) ? p2i_cr_old[15:8] : 8'd0,
                                         (lc_ob && lc_hi) ? p2i_cr_old[7:0] : 8'd0}
                                      : (((wbcap_break_sim == 2'd3) && lc_ob) ? {24'd0, p2i_lc_slow[7:0]} : p2i_lc_slow);
always @(posedge clk)
    if (reset_n && ((lc_rest | {lc_fh, 8'd0, {8{lc_f0k}} & load_cap_fil[7:0]}) !== p2i_lc_rest))                           // (capmis)
        $fatal(1, "P2I CAPREG MISMATCH: beside the L1's bytes %08x, before %08x (in EX %b, register %0d size %0d, slow %08x)", lc_rest, p2i_lc_rest, load_cap_ex,
               load_alu_dst_capture_dst, load_alu_dst_capture_size, load_cap_slow);
// synthesis translate_on
wire [31:0] lc_d = {({16{lc_gd}} & load_cap_raw[31:16]) | ({16{lc_x2}} & {16{lc_sg}}) | lc_rest[31:16] | lc_fh,           // (capmis: lc_f*)
                    lc_s1[1] ? (lc_s1[0] ? {8{lc_sg}} : lc_b0) : (lc_s1[0] ? lc_b1 : lc_rest[15:8]),
                    ({8{lc_g0}} & lc_b0) | lc_rest[7:0] | ({8{lc_f0k}} & load_cap_fil[7:0])};
// synthesis translate_off
longint p2i_wbc_n = 0, p2i_wbc_s = 0, p2i_wbc_x = 0;
wire    p2i_wbc_cross = load_cap_ex && ((load_cap_msize[1] && (load_cap_lane != 2'd0)) || (lc_w && (load_cap_lane == 2'd3)));
always @(posedge clk)
    if (reset_n && load_alu_dst_capture && !load_alu_dst_capture_imm) begin
        if (load_cap_ex) p2i_wbc_n <= p2i_wbc_n + 1; else p2i_wbc_s <= p2i_wbc_s + 1;
        if (p2i_wbc_cross) p2i_wbc_x <= p2i_wbc_x + 1;
        else if (lc_d !== merge_load_forward(load_capture_base, load_alu_dst_capture_data, load_alu_dst_capture_dst, load_alu_dst_capture_size))
            $fatal(1, "P2I WBCAP MISMATCH: the load's value %08x, before %08x (in EX %b, dword %08x lane %0d size %0d sign %b, register %0d size %0d)",
                   lc_d, merge_load_forward(load_capture_base, load_alu_dst_capture_data, load_alu_dst_capture_dst, load_alu_dst_capture_size),
                   load_cap_ex, load_cap_raw, load_cap_lane, load_cap_msize, load_cap_sx, load_alu_dst_capture_dst, load_alu_dst_capture_size);
    end
final $display("[data_unit] wbcap coverage: captures of a load in EX %0d, of another %0d, crossing ones in EX %0d", p2i_wbc_n, p2i_wbc_s,
               p2i_wbc_x);
// synthesis translate_on

always_ff @(posedge clk) begin
    if (!reset_n) begin
        load_wb_dst_base_r <= 32'd0;
        load_wb_forward_data_r <= 32'd0;
    end else if (load_alu_dst_capture) begin
        // P2i Lab (cmpd): a CMP / TEST with an immediate takes it as its other operand
        load_wb_dst_base_r <= load_alu_dst_capture_imm ? load_alu_dst_capture_immval
                                                       : load_capture_base;
        load_wb_forward_data_r <= lc_d;                                       // P2i Lab (wbcap)
    end
end
// synthesis translate_off
// P2i Lab (xload): in a plain load's WB cycle the forwarded value is its destination merged with
// the loaded data, the value write_gpr stores at the end of the cycle: the EX and EA views read it
// in this cycle. A load whose last cycle before WB does not capture leaves an older capture here
// (+p2i_xload_break=3: a crossing load's merge cycle without its capture). Not for ESP: a direct
// POP's or RET's stack update writes ESP with the popped value captured (its ESP reads go through
// z486.sv's forwarded_esp, vipt_esp_fwd).
always @(posedge clk)
    if (reset_n && load_wb_valid && !load_wb_is_alu && !load_wb_noreg && !older_commit_cancel && (load_wb_widx != 3'd4) &&      // (dl, oldc)
        (load_wb_forward_data_r !== merge_load_forward(read_gpr_value(load_wb_widx, 2'd2), load_wb_data,
                                                       load_wb_dst, load_wb_size)))
        $fatal(1, "P2I LDFWD MISMATCH: forwarded %08X, register %08X, data %08X, dst %0d size %0d",
               load_wb_forward_data_r, read_gpr_value(load_wb_widx, 2'd2), load_wb_data,
               load_wb_dst, load_wb_size);
// synthesis translate_on

// P2i Lab (p5, the Fast core, 2026-12-28): EFLAGS.ID (bit 21): a program that can change it knows that CPUID exists. POPFD and IRETD write it at every level, PUSHFD, interrupts
// and task switches save it. +p2i_p5_off (simulation only): no such bit.
logic p5_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_p5_off")) p5_off_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire [31:0] ef_id = p5_off_sim ? 32'd0 : 32'h0020_0000;
`else
wire [31:0] ef_id = 32'd0;
`endif

function automatic logic [31:0] read_alu_source(input logic [5:0] field);
    case (field)
        ALUSRC_EAX, ALUSRC_ECX, ALUSRC_EDX, ALUSRC_EBX, ALUSRC_ESP, ALUSRC_EBP, ALUSRC_ESI,
        ALUSRC_EDI: read_alu_source = 32'd0;            // P2i Lab (oprlast; alucpy: as_af)
        ALUSRC_IMM8: read_alu_source = instr.has_modrm ? instr.immediate : instr.displacement;
        ALUSRC_IMM: read_alu_source = instr.immediate;
        ALUSRC_TMPB: read_alu_source = tmpb;
        ALUSRC_TMPC: read_alu_source = tmpc;
        ALUSRC_TMPD: read_alu_source = tmpd;
        ALUSRC_OPR_R: read_alu_source = 32'd0;          // P2i Lab (oprlast): put in behind the tree
        ALUSRC_TMPG: read_alu_source = tmpg;
        ALUSRC_TMPH: read_alu_source = slctr;
        ALUSRC_PROTUN: read_alu_source = protun;
        ALUSRC_ALLONES: read_alu_source = 32'hffff_ffff;
        ALUSRC_EFLAGS_PUSH: read_alu_source = 32'hfffc_ffff;
        ALUSRC_FLAGS_MASK: read_alu_source = 32'h0007_7fd7 | ef_id;
        ALUSRC_CONST_4000: read_alu_source = 32'h4000;
        ALUSRC_CONST_N200: read_alu_source = 32'hffff_fdff;
        ALUSRC_CONST_8: read_alu_source = 32'd8;
        ALUSRC_CONST_40: read_alu_source = 32'h40;
        ALUSRC_CONST_F0000: read_alu_source = 32'h000f_0000;
        ALUSRC_CONST_0D: read_alu_source = 32'h0d;
        ALUSRC_CONST_5D: read_alu_source = 32'h5d;
        ALUSRC_SIGMA: read_alu_source = fpu_f8 ? 32'h8000_00f8 : sigma;     // P2i Lab (alusrc): fpu_f8 only with this code
        ALUSRC_CONST_FC: read_alu_source = 32'h8000_00fc;
        ALUSRC_CONST_1: read_alu_source = 32'd1;
        ALUSRC_CONST_2: read_alu_source = 32'd2;
        ALUSRC_CONST_16: read_alu_source = 32'd16;
        ALUSRC_CONST_3: read_alu_source = 32'd3;
        ALUSRC_CONST_4: read_alu_source = 32'd4;
        ALUSRC_CONST_6: read_alu_source = 32'd6;
        ALUSRC_CONST_7: read_alu_source = 32'd7;
        ALUSRC_CONST_0F: read_alu_source = 32'h0f;
        ALUSRC_CONST_65: read_alu_source = 32'h65;
        ALUSRC_CONST_1F: read_alu_source = 32'h1f;
        ALUSRC_CONST_FFFF0000: read_alu_source = 32'hffff_0000;
        ALUSRC_CONST_60: read_alu_source = 32'h60;
        ALUSRC_CONST_7FF: read_alu_source = 32'h7ff;
        ALUSRC_CONST_9: read_alu_source = 32'd9;
        ALUSRC_CONST_29: read_alu_source = 32'h29;
        ALUSRC_CONST_70: read_alu_source = 32'h70;
        ALUSRC_CONST_73: read_alu_source = 32'h73;
        ALUSRC_CONST_1FF: read_alu_source = 32'h1ff;
        ALUSRC_CONST_8200: read_alu_source = 32'h8200;
        ALUSRC_CONST_71: read_alu_source = 32'h47;
        ALUSRC_CONST_NEG1: read_alu_source = 32'hffff_ffff;
        ALUSRC_CONST_NEG2: read_alu_source = 32'hffff_fffe;
        ALUSRC_CONST_NEG4: read_alu_source = 32'hffff_fffc;
        ALUSRC_MASK16: read_alu_source = 32'h0000_ffff;
        ALUSRC_CONST_5FFFF: read_alu_source = 32'h0005_ffff | ef_id;   // P2i Lab: the IRETD mask with AC
        ALUSRC_CONST_47FD7: read_alu_source = 32'h0004_7fd7 | ef_id;
        ALUSRC_CONST_0: read_alu_source = 32'd0;
        // P2i Lab: op_size_rd, z486.sv's copy of op_size for this read (equal every cycle)
        ALUSRC_WORDSZ: read_alu_source = is_dword ? 32'd4 :
                                         op_size_rd == 2'd0 ? 32'd1 : 32'd2;
        ALUSRC_NEGWSZ: read_alu_source = is_dword ? 32'hffff_fffc :
                                         op_size_rd == 2'd0 ? 32'hffff_ffff :
                                                           32'hffff_fffe;
        ALUSRC_INCREM: read_alu_source = eflags[10] ?
            (op_size_rd == 2'd0 ? 32'hffff_ffff :
             op_size_rd == 2'd1 ? 32'hffff_fffe : 32'hffff_fffc) :
            (op_size_rd == 2'd0 ? 32'd1 : op_size_rd == 2'd1 ? 32'd2 : 32'd4);
        ALUSRC_BITS_V: read_alu_source = op_size_rd == 2'd0 ? 32'd7 :
                                          op_size_rd == 2'd2 ? 32'd31 : 32'd15;
        // P2i Lab (rshare, then alusrc): DSTREG and SRCREG, the two shared register reads, join behind this tree
        ALUSRC_DSTREG: read_alu_source = 32'd0;
        ALUSRC_SRCREG: read_alu_source = 32'd0;
        ALUSRC_ZERO: read_alu_source = 32'd0;
        default: read_alu_source = 32'd0;
    endcase
endfunction

// synthesis translate_off
// P2i Lab: op_size_sh (the shifter's op_size port) and op_size_rd (read_alu_source above) are
// z486.sv's copies of op_size_du, which drives op_size: equal on every cycle. Checked here from
// the second edge after a reset on (z486.sv checks the registers) ("P2I OPSH MISMATCH"): the two
// ports, the shifter instance's own op_size input (its wiring), and, when the live ALU source is
// one of the six arms that read the size, read_alu_source's value against the base's arms, kept
// here with op_size. The other arms are unchanged and not compared.
function automatic logic [31:0] p2i_opsh_old_alu_source(input logic [5:0] field);
    case (field)
        ALUSRC_WORDSZ: p2i_opsh_old_alu_source = is_dword ? 32'd4 :
                                                 op_size == 2'd0 ? 32'd1 : 32'd2;
        ALUSRC_NEGWSZ: p2i_opsh_old_alu_source = is_dword ? 32'hffff_fffc :
                                                 op_size == 2'd0 ? 32'hffff_ffff :
                                                                   32'hffff_fffe;
        ALUSRC_INCREM: p2i_opsh_old_alu_source = eflags[10] ?
            (op_size == 2'd0 ? 32'hffff_ffff :
             op_size == 2'd1 ? 32'hffff_fffe : 32'hffff_fffc) :
            (op_size == 2'd0 ? 32'd1 : op_size == 2'd1 ? 32'd2 : 32'd4);
        ALUSRC_BITS_V: p2i_opsh_old_alu_source = op_size == 2'd0 ? 32'd7 :
                                                 op_size == 2'd2 ? 32'd31 : 32'd15;
        ALUSRC_DSTREG: p2i_opsh_old_alu_source = read_gpr_load_forwarded(dst_reg_sel_r, op_size);
        ALUSRC_SRCREG: p2i_opsh_old_alu_source = read_gpr_load_forwarded(src_reg_sel_r, op_size);
        default:       p2i_opsh_old_alu_source = 32'd0;     // not compared
    endcase
endfunction
wire        p2i_opsh_sized_src = (alu_source_live == ALUSRC_WORDSZ) ||
                                 (alu_source_live == ALUSRC_NEGWSZ) ||
                                 (alu_source_live == ALUSRC_INCREM) ||
                                 (alu_source_live == ALUSRC_BITS_V) ||
                                 (alu_source_live == ALUSRC_DSTREG) ||
                                 (alu_source_live == ALUSRC_SRCREG);
logic       p2i_opsh_du_rst = 1'b0; // a reset edge has been seen
logic [1:0] p2i_opsh_du_n = 2'd0;   // edges since the reset release, saturating at 2
always @(posedge clk) begin
    if (!reset_n) begin
        p2i_opsh_du_rst <= 1'b1;
        p2i_opsh_du_n <= 2'd0;
    end else if (p2i_opsh_du_n != 2'd2)
        p2i_opsh_du_n <= p2i_opsh_du_n + 2'd1;
    if (reset_n && p2i_opsh_du_rst && (p2i_opsh_du_n != 2'd0)) begin
        if ((op_size_sh !== op_size) || (op_size_rd !== op_size) ||
            (shifter_inst.op_size !== op_size))
            $fatal(1, "P2I OPSH MISMATCH: data unit ports op_size=%0d op_size_sh=%0d op_size_rd=%0d, shifter op_size=%0d",
                   op_size, op_size_sh, op_size_rd, shifter_inst.op_size);
        if (p2i_opsh_sized_src &&
            (alu_source_value_live !== p2i_opsh_old_alu_source(alu_source_live)))
            $fatal(1, "P2I OPSH MISMATCH: ALU source %02x read %08x, base read %08x (op_size=%0d op_size_rd=%0d)",
                   alu_source_live, alu_source_value_live,
                   p2i_opsh_old_alu_source(alu_source_live), op_size, op_size_rd);
    end
end
// synthesis translate_on

function automatic logic [31:0] read_source(input logic [5:0] field);
    case (field)
        // P2i Lab (oprlast): read_factored_gpr_source's (no word reads SRC_EBX through either)
        SRC_EAX, SRC_ECX, SRC_EDX, SRC_ESP, SRC_EBP, SRC_ESI, SRC_EDI: read_source = 32'd0;
        SRC_EIP: read_source = eip;
        SRC_EFLAGS: read_source = eflags;
        SRC_CR0: read_source = cr0;
        SRC_CR2: read_source = cr2;
        SRC_TMPB: read_source = tmpb;
        SRC_TMPC: read_source = tmpc;
        SRC_TMPD: read_source = tmpd;
        SRC_TMPE: read_source = tmpe;
        SRC_TMPF: read_source = tmpf;
        SRC_FLAGSB: read_source = flags_backup;
        SRC_TMPG: read_source = tmpg;
        SRC_TMPH: read_source = tmph;
        SRC_TMP_TR: read_source = slctr;
        SRC_COUNTR: read_source = countr;
        SRC_PROTUN: read_source = protun;
        SRC_TMPeIP: read_source = tmpeip;
        // The whole saved ESP: a fault restores it (898, AB9) whatever the code size.
        SRC_TMPeSP: read_source = tmpesp;
        SRC_DR6: read_source = dr6;
        SRC_DR7: read_source = dr7;
        SRC_CSOPCD: read_source = csopcd;
        SRC_OPROFF: read_source = oproff;
        // P2i Lab (fptr): the x87 pointers (see "the x87 pointers" above)
        SRC_FSVeIP: read_source = fsveip;
        SRC_X87_FOPRAW: read_source = {16'd0, x87_fop[7:0], 5'b11011, x87_fop[10:8]};
        SRC_X87_CSFOP: read_source = {5'd0, x87_fop, csopcd[15:0]};
        // MDTMP is factored beside this generic mux below. Keeping its
        // registered mul/div result out of this large source tree shortens
        // the common quotient/product-to-GPR writeback path.
        SRC_MDTMP: read_source = 32'd0;
        SRC_SIGMA: read_source = sigma;
        SRC_IMM: read_source = instr.immediate;
        SRC_ES: read_source = {16'd0, es};
        SRC_CS: read_source = {16'd0, cs};
        SRC_SS: read_source = {16'd0, ss};
        SRC_DS: read_source = {16'd0, ds};
        SRC_FS: read_source = {16'd0, fs};
        SRC_GS: read_source = {16'd0, gs};
        SRC_LDTR: read_source = {16'd0, ldtr};
        SRC_TR: read_source = {16'd0, tr};
        SRC_SLCTR: read_source = {16'd0, slctr[15:3], 3'b000};
        // Width-sensitive GPR sources are factored beside this generic mux.
        SRC_eAX_AL: read_source = 32'd0;
        SRC_eDX_AH: read_source = 32'd0;
        SRC_OPR_R: read_source = 32'd0;                 // P2i Lab (oprlast): put in behind the tree
        SRC_IRF2: read_source = ind;
        SRC_EA: read_source = ea;
        SRC_eCX: read_source = 32'd0;                   // P2i Lab (oprlast): read_factored_gpr_source's
        SRC_IRF: read_source = 32'd0;
        SRC_USTEP_SEG_INDEX: read_source = {24'd0, 5'b10100, seg_reg_sel};
        SRC_FOP: read_source = {21'd0, instr.fop};
        SRC_SEGREG: begin
            case (seg_reg_sel)
                3'd0: read_source = {16'd0, es};
                3'd1: read_source = {16'd0, cs};
                3'd2: read_source = {16'd0, ss};
                3'd3: read_source = {16'd0, ds};
                3'd4: read_source = {16'd0, fs};
                3'd5: read_source = {16'd0, gs};
                default: read_source = 32'd0;
            endcase
        end
        SRC_DSTREG: read_source = 32'd0;
        SRC_SRCREG: read_source = 32'd0;
        SRC_NEG1: read_source = 32'hffff_ffff;
        default: read_source = 32'd0;
    endcase
endfunction

function automatic logic source_is_factored_gpr(input logic [5:0] field);
    case (field)
        SRC_eAX_AL, SRC_eDX_AH, SRC_IRF, SRC_DSTREG, SRC_SRCREG,
        SRC_EAX, SRC_ECX, SRC_EDX, SRC_EBX, SRC_ESP, SRC_EBP, SRC_ESI, SRC_EDI, SRC_eCX:     // P2i Lab (oprlast)
            source_is_factored_gpr = 1'b1;
        default: source_is_factored_gpr = 1'b0;
    endcase
endfunction

// These five sources share the byte/word/dword register formatter. Keeping
// them beside the generic microcode source mux prevents op_size from crossing
// the full source tree before descriptor and architectural writeback.
function automatic logic [31:0] read_factored_gpr_source(
    input logic [5:0] field
);
    case (field)
        // P2i Lab (rshare): the two shared register reads, at this tree's sizes
        SRC_DSTREG: read_factored_gpr_source = rs_src_dst;
        SRC_SRCREG: read_factored_gpr_source = rs_src_src;
        default: read_factored_gpr_source = sf_val;     // P2i Lab (oprlast): the microcode's own
    endcase
endfunction

// P2i Lab (protsrc and wrown, space only, 2026-12-23): the protection unit (words that write PROTUN), CS and the data of a WR W had readers
// of their own beside the common tree. The first two already took the common tree's value for every source they did not name, so nothing
// was gained in time, and for the named ones the common tree gives the same value (91C, PROTUN<-COUNTR, belongs to the 386's LOADALL, an
// invalid opcode on a 486: it never runs). The three readers stay here for the simulation: check "P2I PROTSRC" wherever a word uses them.
// synthesis translate_off
function automatic logic [31:0] read_protection_source(
    input logic [5:0] field,
    input logic [31:0] generic_value
);
    case (field)
        SRC_ZERO:    read_protection_source = 32'd0;
        SRC_NEG1:    read_protection_source = 32'hffff_ffff;
        SRC_CR0:     read_protection_source = cr0;
        SRC_TMPH:    read_protection_source = tmph;
        SRC_TMP_TR:  read_protection_source = slctr;
        SRC_COUNTR,
        SRC_PROTUN:  read_protection_source = protun;
        SRC_SIGMA:   read_protection_source = sigma;
        SRC_CS:      read_protection_source = {16'd0, cs};
        SRC_OPR_R:   read_protection_source = opr_r;
        SRC_IRF2:    read_protection_source = ind;
        SRC_TMPE:    read_protection_source = tmpe;
        SRC_DSTREG:  read_protection_source = read_gpr_value(dst_reg_sel_r,
                                                              srcreg_size);
        SRC_SRCREG:  read_protection_source = read_gpr_value(src_reg_sel_r,
                                                              op_size);
        default:     read_protection_source = generic_value;
    endcase
endfunction

function automatic logic [15:0] read_cs_source(
    input logic [5:0] field,
    input logic [31:0] generic_value
);
    case (field)
        SRC_SIGMA:  read_cs_source = sigma[15:0];
        SRC_TMPH:   read_cs_source = tmph[15:0];
        SRC_OPR_R:  read_cs_source = opr_r[15:0];
        SRC_PROTUN: read_cs_source = protun[15:0];
        default:    read_cs_source = generic_value[15:0];
    endcase
endfunction

// WR W uses a small, fixed subset of the microcode source field. Keep the
// generic source mux off the write-data path into paging and the cache.
function automatic logic [31:0] read_memory_write_source(input logic [5:0] field);
    case (field)
        SRC_TMPB:   read_memory_write_source = tmpb;
        SRC_CR0:    read_memory_write_source = cr0;
        SRC_IMM:    read_memory_write_source = instr.immediate;
        SRC_FOP:    read_memory_write_source = {21'd0, instr.fop};
        SRC_PROTUN: read_memory_write_source = protun;
        SRC_SIGMA:  read_memory_write_source = sigma;
        SRC_ES:     read_memory_write_source = {16'd0, es};
        SRC_CS:     read_memory_write_source = {16'd0, cs};
        SRC_SS:     read_memory_write_source = {16'd0, ss};
        SRC_DS:     read_memory_write_source = {16'd0, ds};
        SRC_FS:     read_memory_write_source = {16'd0, fs};
        SRC_GS:     read_memory_write_source = {16'd0, gs};
        SRC_LDTR:   read_memory_write_source = {16'd0, ldtr};
        SRC_TR:     read_memory_write_source = {16'd0, tr};
        SRC_SEGREG: begin
            case (seg_reg_sel)
                3'd0: read_memory_write_source = {16'd0, es};
                3'd1: read_memory_write_source = {16'd0, cs};
                3'd2: read_memory_write_source = {16'd0, ss};
                3'd3: read_memory_write_source = {16'd0, ds};
                3'd4: read_memory_write_source = {16'd0, fs};
                3'd5: read_memory_write_source = {16'd0, gs};
                default: read_memory_write_source = 32'd0;
            endcase
        end
        SRC_IRF: read_memory_write_source = opr_put(sf_val, sf_lanes);      // P2i Lab (oprlast)
        default: read_memory_write_source = 32'd0;
    endcase
endfunction
// synthesis translate_on

// P2i Lab (oprlast): where OPR_R's bytes go behind the two trees
// (pmeq: each kind's lanes gated in their own gate; the kinds are values of one field, so that one of them at most counts)
`Z486_KEEP_NODE wire       sf_g   = src_pre[3] && !sf_ah;
`Z486_KEEP_NODE wire [4:0] sl_dst = {5{src_pre[6]}} & rl_src_dst;
`Z486_KEEP_NODE wire [4:0] sl_src = {5{src_pre[5]}} & rl_src_src;
`Z486_KEEP_NODE wire [4:0] sl_own = {5{sf_g}} & sf_lrg;
`Z486_KEEP_NODE wire [4:0] sl_ah  = {5{src_pre[3] && sf_ah}} & sf_lah;
wire [4:0]  src_lanes = ({5{src_pre[7]}} & 5'b11001) | sl_dst | sl_src | sl_own | sl_ah;            // (srcsel: OPR_R, DSTREG, SRCREG, the word's own)
`Z486_KEEP_NODE wire [4:0] al_dst = {5{alu_src_pre[1]}} & rl_alu_dst;
`Z486_KEEP_NODE wire [4:0] al_src = {5{alu_src_pre[0]}} & rl_alu_src;
`Z486_KEEP_NODE wire [4:0] al_own = {5{af_is && (oprlast_break_sim != 3'd2)}} & af_lanes;
wire [4:0]  alu_lanes = ({5{alu_src_pre[2]}} & 5'b11001) | al_dst | al_src | al_own;                 // (alusrc: OPR_R, DSTREG, SRCREG, the word's own)
// synthesis translate_off
longint p2i_pmq_n [0:3] = '{default: 0};
wire [4:0]  p2i_pmq_dst  = opr_lanes(dst_reg_sel_r, srcreg_size_src);
wire [4:0]  p2i_pmq_own  = (src_pre[1] && (op_size_src == 2'd0) && (srcsel_break_sim != 2'd3)) ? opr_lanes(3'd4, 2'd0) :
                                                                                                 opr_lanes(sf_idx, sf_dw ? 2'd2 : sf_by ? 2'd0 : 2'd1);
wire [4:0]  p2i_pmq_sold = src_pre[7] ? 5'b11001 : src_pre[6] ? ((oprlast_break_sim == 3'd3) ? 5'd0 : p2i_pmq_dst) :
                           src_pre[5] ? opr_lanes(src_reg_sel_r, op_size_src) : src_pre[3] ? p2i_pmq_own : 5'd0;
wire [4:0]  p2i_pmq_aold = alu_src_pre[2] ? 5'b11001 : alu_src_pre[1] ? opr_lanes(dst_reg_sel_r, op_size_rd) :
                           alu_src_pre[0] ? opr_lanes(src_reg_sel_r, op_size_rd) :
                           (af_is && (oprlast_break_sim != 3'd2)) ? opr_lanes(af_ix, 2'd2) : 5'd0;
always @(posedge clk) if (reset_n && (^{src_pre, alu_src_pre} !== 1'bx)) begin
    if ((src_lanes !== p2i_pmq_sold) || (alu_lanes !== p2i_pmq_aold))
        $fatal(1, "P2I PMEQ MISMATCH: OPR_R's bytes in the operands %b %b, before %b %b (kinds %b %b, mask %b form %0d, registers %0d %0d %0d %0d)", src_lanes, alu_lanes,
               p2i_pmq_sold, p2i_pmq_aold, src_pre, alu_src_pre, pend_mem_mask_r, recipe_memory_mode, dst_reg_sel_r, src_reg_sel_r, sf_idx, af_ix);
    if ({pmq_src_w, pmq_src_b, pmq_dst_w, pmq_dst_b} !== {pend_mem_mask_r[src_reg_sel_r], pend_mem_mask_r[{1'b0, src_reg_sel_r[1:0]}],
                                                          pend_mem_mask_r[dst_reg_sel_r], pend_mem_mask_r[{1'b0, dst_reg_sel_r[1:0]}]})
        $fatal(1, "P2I PMEQ MISMATCH: the load's register is SRCREG's, DSTREG's (as a word, a byte) %b, by its mask %b (registers %0d %0d)",
               {pmq_src_w, pmq_src_b, pmq_dst_w, pmq_dst_b}, pend_mem_mask_r, src_reg_sel_r, dst_reg_sel_r);
    if (exec) begin
        if (src_pre[6] && (sl_dst != 5'd0)) p2i_pmq_n[0] <= p2i_pmq_n[0] + 1;
        if (src_pre[5] && (sl_src != 5'd0)) p2i_pmq_n[1] <= p2i_pmq_n[1] + 1;
        if (src_pre[3] && ((sl_own | sl_ah) != 5'd0)) p2i_pmq_n[2] <= p2i_pmq_n[2] + 1;
        if ((al_dst | al_src | al_own) != 5'd0) p2i_pmq_n[3] <= p2i_pmq_n[3] + 1;
    end
end
final $display("[data_unit] pmeq coverage: words that read the register of the load just ended: DSTREG %0d, SRCREG %0d, their own %0d, as the ALU's second operand %0d",
               p2i_pmq_n[0], p2i_pmq_n[1], p2i_pmq_n[2], p2i_pmq_n[3]);
// synthesis translate_on
// P2i Lab (alusrc, timing only, 2026-12-17): the ALU's second operand. The registers that the instruction names (SRCREG, DSTREG)
// stood behind the whole selection of the ALU source, six LUTs in front of the adder; they are its most frequent and latest
// values. Here each is put to its size and gated in one LUT (as_src, as_dst: the word's ALU source, predecoded beside the word),
// everything else comes from the former selection (as_rest, 0 for those two), and one LUT per bit ORs the three and takes
// OPR_R's bytes (oprlast). The x87's port address (fpu_f8) stands in SIGMA's place in the selection, whose code such a word
// holds; alu_source_value_live is then the same value (its readers, COUNTR and the segment commands SDES and SDEL, are in no
// such word: checked). Check "P2I ALUSRC" (simulation) against the former selection. +p2i_alusrc_break=N (simulation only,
// broken versions for it): 1, no DSTREG; 2, OPR_R's bytes ORed to the register's own; 3, the x87's port address left out.
logic [1:0] alusrc_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_alusrc_break=%d", alusrc_break_sim)) alusrc_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] as_src  = alu_src_pre[0] ? rs_alu_src : 32'd0;
`Z486_KEEP_NODE wire [31:0] as_dst  = (alu_src_pre[1] && (alusrc_break_sim != 2'd1)) ? rs_alu_dst : 32'd0;
function automatic logic [31:0] st_pick(input logic [1:0] k, input logic [31:0] a, input logic [31:0] b, input logic [31:0] c);
    st_pick = ({32{!k[1] &&  k[0]}} & a) | ({32{k[1] && !k[0]}} & b) | ({32{k[1] && k[0]}} & c);
endfunction
// P2i Lab (alurest, space only, 2026-12-23): THE OTHER SOURCES OF THE SECOND OPERAND. One selection of fifty codes stood here (read_alu_source,
// kept for the check). Nine of them are registers: three gates of five inputs a bit pick among three each, as in the first operand's tree
// (srcoh). The others are constants, a table of the word's field; four of these depend on the operand's size and on the direction flag.
// Check "P2I ALUREST" (simulation) in every clock. +p2i_alurest_break=N (simulation only, broken versions for it): 1, the x87's port
// address is left out; 2, the string step does not look at the direction flag; 3, an IMM8 without a ModR/M byte takes the immediate.
logic [1:0] alurest_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_alurest_break=%d", alurest_break_sim)) alurest_break_sim = 2'd0;
// synthesis translate_on
wire        ar_disp = (af_tree == ALUSRC_IMM8) && !instr.has_modrm && (alurest_break_sim != 2'd3);
`Z486_KEEP_NODE wire [1:0] ar_k0 = {ar_disp || (af_tree == ALUSRC_TMPB),
                                    ((af_tree == ALUSRC_IMM8) && !ar_disp) || (af_tree == ALUSRC_IMM) || (af_tree == ALUSRC_TMPB)};
`Z486_KEEP_NODE wire [1:0] ar_k1 = {(af_tree == ALUSRC_TMPD) || (af_tree == ALUSRC_TMPG), (af_tree == ALUSRC_TMPC) || (af_tree == ALUSRC_TMPG)};
`Z486_KEEP_NODE wire [1:0] ar_k2 = {(af_tree == ALUSRC_PROTUN) || ((af_tree == ALUSRC_SIGMA) && !fpu_f8),
                                    (af_tree == ALUSRC_TMPH) || ((af_tree == ALUSRC_SIGMA) && !fpu_f8)};
`Z486_KEEP_NODE wire [31:0] ar_n0 = st_pick(ar_k0, instr.immediate, instr.displacement, tmpb);
`Z486_KEEP_NODE wire [31:0] ar_n1 = st_pick(ar_k1, tmpc, tmpd, tmpg);
`Z486_KEEP_NODE wire [31:0] ar_n2 = st_pick(ar_k2, slctr, protun, sigma);
function automatic logic [31:0] ar_table(input logic [5:0] field);
    case (field)
        ALUSRC_ALLONES, ALUSRC_CONST_NEG1: ar_table = 32'hffff_ffff;
        ALUSRC_EFLAGS_PUSH:  ar_table = 32'hfffc_ffff;
        ALUSRC_FLAGS_MASK:   ar_table = 32'h0007_7fd7 | ef_id;
        ALUSRC_CONST_4000:   ar_table = 32'h4000;
        ALUSRC_CONST_N200:   ar_table = 32'hffff_fdff;
        ALUSRC_CONST_8:      ar_table = 32'd8;
        ALUSRC_CONST_40:     ar_table = 32'h40;
        ALUSRC_CONST_F0000:  ar_table = 32'h000f_0000;
        ALUSRC_CONST_0D:     ar_table = 32'h0d;
        ALUSRC_CONST_5D:     ar_table = 32'h5d;
        ALUSRC_CONST_FC:     ar_table = 32'h8000_00fc;
        ALUSRC_CONST_1:      ar_table = 32'd1;
        ALUSRC_CONST_2:      ar_table = 32'd2;
        ALUSRC_CONST_16:     ar_table = 32'd16;
        ALUSRC_CONST_3:      ar_table = 32'd3;
        ALUSRC_CONST_4:      ar_table = 32'd4;
        ALUSRC_CONST_6:      ar_table = 32'd6;
        ALUSRC_CONST_7:      ar_table = 32'd7;
        ALUSRC_CONST_0F:     ar_table = 32'h0f;
        ALUSRC_CONST_65:     ar_table = 32'h65;
        ALUSRC_CONST_1F:     ar_table = 32'h1f;
        ALUSRC_CONST_FFFF0000: ar_table = 32'hffff_0000;
        ALUSRC_CONST_60:     ar_table = 32'h60;
        ALUSRC_CONST_7FF:    ar_table = 32'h7ff;
        ALUSRC_CONST_9:      ar_table = 32'd9;
        ALUSRC_CONST_29:     ar_table = 32'h29;
        ALUSRC_CONST_70:     ar_table = 32'h70;
        ALUSRC_CONST_73:     ar_table = 32'h73;
        ALUSRC_CONST_1FF:    ar_table = 32'h1ff;
        ALUSRC_CONST_8200:   ar_table = 32'h8200;
        ALUSRC_CONST_71:     ar_table = 32'h47;
        ALUSRC_CONST_NEG2:   ar_table = 32'hffff_fffe;
        ALUSRC_CONST_NEG4:   ar_table = 32'hffff_fffc;
        ALUSRC_MASK16:       ar_table = 32'h0000_ffff;
        ALUSRC_CONST_5FFFF:  ar_table = 32'h0005_ffff | ef_id;
        ALUSRC_CONST_47FD7:  ar_table = 32'h0004_7fd7 | ef_id;
        default:             ar_table = 32'd0;
    endcase
endfunction
// a size in bytes or its negative (WORDSZ, NEGWSZ, the string step INCREM), or the operand's bits less one (BITS_V)
wire        ar_wsz  = (af_tree == ALUSRC_WORDSZ) || (af_tree == ALUSRC_NEGWSZ);
wire        ar_inc  = (af_tree == ALUSRC_INCREM);
wire        ar_btv  = (af_tree == ALUSRC_BITS_V);
wire        ar_neg  = (af_tree == ALUSRC_NEGWSZ) || (ar_inc && eflags[10] && (alurest_break_sim != 2'd2));
wire        ar_b1   = (op_size_rd == 2'd0) && (ar_inc || (ar_wsz && !is_dword));                                  // one byte
wire        ar_b2   = (ar_inc && (op_size_rd == 2'd1)) || (ar_wsz && !is_dword && (op_size_rd != 2'd0));          // two
wire        ar_b4   = (ar_inc && op_size_rd[1]) || (ar_wsz && is_dword);                                          // four
wire [31:0] ar_size = {{27{ar_neg}}, ar_neg || (ar_btv && (op_size_rd == 2'd2)), ar_neg || (ar_btv && (op_size_rd != 2'd0)),
                       ar_btv || ar_b4 || ar_neg, ar_btv || ar_b2 || (ar_neg && ar_b1), ar_btv || ar_b1};
`Z486_KEEP_NODE wire [31:0] ar_const = ar_table(af_tree) | {{29{ar_size[31]}}, ar_size[2:0]} | {27'd0, ar_size[4:3], 3'd0} |
                                       {(af_tree == ALUSRC_SIGMA) && fpu_f8 && (alurest_break_sim != 2'd1), 23'd0,
                                        {5{(af_tree == ALUSRC_SIGMA) && fpu_f8 && (alurest_break_sim != 2'd1)}}, 3'd0};
`Z486_KEEP_NODE wire [31:0] as_rest = ar_n0 | ar_n1 | ar_n2 | ar_const;                                                      // (alucpy)
// synthesis translate_off
longint p2i_arst_n[4];
initial for (int k = 0; k < 4; k++) p2i_arst_n[k] = 0;
always @(posedge clk) if (reset_n) begin
    if (as_rest !== read_alu_source(af_tree))
        $fatal(1, "P2I ALUREST MISMATCH: ALU source %02x gives %08x, before %08x (size %0d dword %b DF %b modrm %b port %b)", af_tree, as_rest,
               read_alu_source(af_tree), op_size_rd, is_dword, eflags[10], instr.has_modrm, fpu_f8);
    if (exec && (ar_k0 != 2'd0)) p2i_arst_n[0] <= p2i_arst_n[0] + 1;
    if (exec && ((ar_k1 != 2'd0) || (ar_k2 != 2'd0))) p2i_arst_n[1] <= p2i_arst_n[1] + 1;
    if (exec && (ar_wsz || ar_inc || ar_btv)) p2i_arst_n[2] <= p2i_arst_n[2] + 1;
    if (exec && fpu_f8) p2i_arst_n[3] <= p2i_arst_n[3] + 1;
end
final $display("[data_unit] alurest coverage: words with an immediate, a displacement or TMPB %0d, another register %0d, a size %0d, the x87's port %0d",
               p2i_arst_n[0], p2i_arst_n[1], p2i_arst_n[2], p2i_arst_n[3]);
// synthesis translate_on
assign seg_tval = ar_n0 | ar_n1;                                                                                            // P2i Lab (segsrc)
`Z486_KEEP_NODE wire [31:0] as_af   = af_is ? af_val : 32'd0;                                                                // P2i Lab (alucpy)
`Z486_KEEP_NODE wire [15:0] as_opr  = {(alu_lanes[2] ? opr_r[7:0] : 8'd0) | (alu_lanes[3] ? opr_r[15:8] : 8'd0),
                                       (alu_lanes[0] ? opr_r[7:0] : 8'd0) | (alu_lanes[1] ? opr_r[15:8] : 8'd0)};
`Z486_KEEP_NODE wire [1:0]  as_own  = (alusrc_break_sim == 2'd2) ? 2'b11 :
                                      {!alu_lanes[2] && !alu_lanes[3], !alu_lanes[0] && !alu_lanes[1]};
// P2i Lab (srcsel): see sf_irf above
`Z486_KEEP_NODE wire [31:0] ss_src  = src_pre[5] ? rs_src_src : 32'd0;
`Z486_KEEP_NODE wire [31:0] ss_dst  = (src_pre[6] && (srcsel_break_sim != 2'd1)) ? rs_src_dst : 32'd0;
// P2i Lab (srcoh, timing only, 2026-12-22): the tree chose among forty registers by the source field, five gates one behind the other, in
// front of everything that a word computes. Its selects are decoded with the word now (src_tn_predecode): one gate takes three registers
// and two selects, and one more ORs the groups; the rare ones go through a gate in between. Checks: "P2I SRCCPY" (the selects) and
// "P2I SRCSEL" (the value, against read_source).
wire [27:0] st_k = src_tree ^ {27'd0, srccpy_break_sim == 2'd2};
`Z486_KEEP_NODE wire [31:0] st_n0 = st_pick(st_k[1:0],   tmpb, tmpc, sigma);
`Z486_KEEP_NODE wire [31:0] st_n1 = st_pick(st_k[3:2],   tmpg, tmpe, countr);
`Z486_KEEP_NODE wire [31:0] st_n2 = st_pick(st_k[5:4],   eip, ind, instr.immediate);
`Z486_KEEP_NODE wire [31:0] st_n3 = st_pick(st_k[7:6],   slctr, tmph, eflags);
`Z486_KEEP_NODE wire [31:0] st_n4 = st_pick(st_k[9:8],   cr0, tmpd, tmpf);
`Z486_KEEP_NODE wire [31:0] st_n5 = st_pick(st_k[11:10], tmpeip, tmpesp, flags_backup);
`Z486_KEEP_NODE wire [31:0] st_n6 = st_pick(st_k[13:12], protun, ea, oproff);
`Z486_KEEP_NODE wire [31:0] st_n7 = st_pick(st_k[15:14], dr6, dr7, cr2);
`Z486_KEEP_NODE wire [31:0] st_n8 = st_pick(st_k[17:16], csopcd, fsveip, {5'd0, x87_fop, csopcd[15:0]});
`Z486_KEEP_NODE wire [1:0]  st_s0 = st_k[26] ? {(seg_reg_sel == 3'd1) || (seg_reg_sel == 3'd2), (seg_reg_sel == 3'd0) || (seg_reg_sel == 3'd2)} : st_k[19:18];
`Z486_KEEP_NODE wire [1:0]  st_s1 = st_k[26] ? {(seg_reg_sel == 3'd4) || (seg_reg_sel == 3'd5), (seg_reg_sel == 3'd3) || (seg_reg_sel == 3'd5)} : st_k[21:20];
wire [31:0] st_m0w = st_pick(st_s0, {16'd0, es}, {16'd0, cs}, {16'd0, ss});
wire [31:0] st_m1w = st_pick(st_s1, {16'd0, ds}, {16'd0, fs}, {16'd0, gs});
wire [31:0] st_m2w = st_pick(st_k[23:22], {16'd0, ldtr}, {16'd0, tr}, {16'd0, slctr[15:3], 3'b000});
wire [31:0] st_m3w = st_pick(st_k[25:24], {16'd0, x87_fop[7:0], 5'b11011, x87_fop[10:8]}, {21'd0, instr.fop}, {24'd0, 5'b10100, seg_reg_sel});
`Z486_KEEP_NODE wire [15:0] st_m0 = st_m0w[15:0];
`Z486_KEEP_NODE wire [15:0] st_m1 = st_m1w[15:0];
`Z486_KEEP_NODE wire [15:0] st_m2 = st_m2w[15:0];
`Z486_KEEP_NODE wire [15:0] st_m3 = st_m3w[15:0];
`Z486_KEEP_NODE wire [31:0] st_t2 = st_n4 | st_n5 | st_n6 | st_n7 | st_n8 | {32{st_k[27]}};
`Z486_KEEP_NODE wire [15:0] st_t3 = st_m0 | st_m1 | st_m2 | st_m3;
`Z486_KEEP_NODE wire [31:0] ss_tree = st_n0 | st_n1 | st_n2 | st_n3 | st_t2 | {16'd0, st_t3};
// P2i Lab (segsrc, segmentation_unit.sv): the first operand of the words that write a descriptor: TMPB, TMPC, SIGMA, TMPG, TMPE, COUNTR, MDTMP, OPR_R, ones
logic segsrc3_break_sim = 1'b0;
// synthesis translate_off
logic [1:0] segsrc_break_v;
initial if ($value$plusargs("p2i_segsrc_break=%d", segsrc_break_v)) segsrc3_break_sim = (segsrc_break_v == 2'd3);
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] sg_x = ({32{src_pre[7]}} & opr_r) | ({32{src_pre[4]}} & muldiv_result) | {32{st_k[27]}};
assign seg_sval = ((segsrc3_break_sim && (st_k[1:0] == 2'd3)) ? 32'd0 : st_n0) | st_n1 | sg_x;
// P2i Lab (sstree, timing only, 2026-12-20): the tree, the longest of the sources, passed through ss_rest; the last gate takes it directly
// (six inputs a bit). Checks "P2I SRCSEL" as before.
`Z486_KEEP_NODE wire [31:0] ss_rest = ({32{src_pre[4]}} & muldiv_result) | ({32{src_pre[3]}} & sf_val);
`Z486_KEEP_NODE wire [15:0] ss_opr  = {(src_lanes[2] ? opr_r[7:0] : 8'd0) | (src_lanes[3] ? opr_r[15:8] : 8'd0),
                                       (src_lanes[0] ? opr_r[7:0] : 8'd0) | (src_lanes[1] ? opr_r[15:8] : 8'd0)};
`Z486_KEEP_NODE wire [1:0]  ss_own  = {!src_lanes[2] && !src_lanes[3], !src_lanes[0] && !src_lanes[1]};
always_comb begin
    source_value_live = {src_lanes[4] ? opr_r[31:16] : (ss_src[31:16] | ss_dst[31:16] | ss_rest[31:16] | ss_tree[31:16]),             // (sstree)
                         ss_opr[15:8] | ({8{ss_own[1]}} & (ss_src[15:8] | ss_dst[15:8] | ss_rest[15:8] | ss_tree[15:8])),
                         ss_opr[7:0]  | ({8{ss_own[0]}} & (ss_src[7:0]  | ss_dst[7:0]  | ss_rest[7:0]  | ss_tree[7:0]))};
    // P2i Lab (alusrc): see as_src above
    alu_src = {alu_lanes[4] ? opr_r[31:16] : (as_src[31:16] | as_dst[31:16] | as_rest[31:16] | as_af[31:16]),                      // (alucpy)
               as_opr[15:8] | ({8{as_own[1]}} & (as_src[15:8] | as_dst[15:8] | as_rest[15:8] | as_af[15:8])),
               as_opr[7:0]  | ({8{as_own[0]}} & (as_src[7:0]  | as_dst[7:0]  | as_rest[7:0]  | as_af[7:0]))};
    alu_source_value_live = alu_src;
    // source_field is a timing replica of source_live (both load from the
    // same ROM word on the same enable), so one source tree serves both.
    alu_dst = source_value_live;
    dest_value = alu_dst;
    protection_source_value = (spc_break_sim == 4'd3) ? {source_value_live[31:1], 1'b0} : source_value_live;                  // (protsrc)
    protection_source_low16_nonzero = |protection_source_value[15:0];
    cs_source_value = (spc_break_sim == 4'd4) ? {source_value_live[15:3], 3'd0} : source_value_live[15:0];
end

// P2i Lab (ivsrc, timing only, both cores, 2026-12-24): THE TWO OPERANDS OF A MICROCODE WORD'S ADDRESS, from the sources that such words use (z486_pkg.sv,
// ivs_predecode). A register that the word or the instruction names, and OPR_R, come as they do for every other word, beside the trees; IND, the step and a
// Jcc's held displacement are among the terms. For a linear address with a 16-bit offset the bits 31:16 are taken away in the same last gate.
// Check "P2I IVSRC MISMATCH" (address_unit.sv, simulation). +p2i_ivsrc_break=N (simulation only, broken versions for it): 1, COUNTR counts as 0; 2, a string
// step does not look at the direction flag; 3, the x87's port loses its bit 31; 4, the second operand keeps its bits 31:16; 5, a Jcc adds the step.
logic [2:0] ivsrc_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_ivsrc_break=%d", ivsrc_break_sim)) ivsrc_break_sim = 3'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] iv_n0 = st_pick(iv_pre[1:0], tmpb, tmpc, sigma);
`Z486_KEEP_NODE wire [31:0] iv_n1 = st_pick(iv_pre[3:2], tmpg, tmpe, (ivsrc_break_sim == 3'd1) ? 32'd0 : countr);
`Z486_KEEP_NODE wire [31:0] iv_n2 = st_pick(iv_pre[5:4], eip, tmph, instr.immediate);
`Z486_KEEP_NODE wire [31:0] iv_n3 = st_pick(iv_pre[7:6], slctr, tmpd, tmpeip);
`Z486_KEEP_NODE wire [31:0] iv_n4 = st_pick(iv_pre[9:8], ea, {16'd0, ldtr}, {16'd0, slctr[15:3], 3'b000});
`Z486_KEEP_NODE wire [31:0] iv_n5 = iv_n3 | iv_n4 | {32{iv_pre[10]}} | ({32{iv_pre[11]}} & ind);
`Z486_KEEP_NODE wire [31:0] iv_ga = {32{iv_pre[12]}} & {src_lanes[4] ? opr_r[31:16] : (ss_src[31:16] | ss_dst[31:16] | ss_rest[31:16]),
                                                        ss_opr[15:8] | ({8{ss_own[1]}} & (ss_src[15:8] | ss_dst[15:8] | ss_rest[15:8])),
                                                        ss_opr[7:0]  | ({8{ss_own[0]}} & (ss_src[7:0]  | ss_dst[7:0]  | ss_rest[7:0]))};
`Z486_KEEP_NODE wire [31:0] iv_ak = iv_n0 | iv_n1 | iv_n2 | iv_n5 | iv_ga;
`Z486_KEEP_NODE wire [15:0] iv_xak = (iv_n0[31:16] | iv_n1[31:16] | iv_n2[31:16] | iv_n5[31:16] | iv_ga[31:16]) & ~{16{iv_m16}};
assign iv_a  = iv_ak;
assign iv_xa = iv_xak;

`Z486_KEEP_NODE wire [31:0] iv_m0 = st_pick(iv_pre[14:13], tmpb, tmpc, sigma);
`Z486_KEEP_NODE wire [31:0] iv_m1 = {32{iv_pre[15]}} & (instr.has_modrm ? instr.immediate : instr.displacement);                // IMM8
// P2i Lab (ivlast, timing only, both cores, 2026-12-25): A LOAD'S DATA LAST IN THE SECOND OPERAND. Whether OPR_R stands in a register's place there (alu_lanes: the word's own register against the load's, four gates
// behind the ROM's register) went to the registers' corner of the chip, chose in front of the other sources and came back to the adder: -4.99 ns at 110 MHz, and in five of six compiles. The registers as the file
// has them (iv_gr) and the other sources (iv_br) stand in nodes of their own now; OPR_R and that choice enter the operand's last gate. The same function: checks "P2I IVLAST" (the former gates, every clock) and
// "P2I IVSRC". +p2i_ivlast_break=N (simulation only, broken versions for them): 1, OPR_R's upper half does not come; 2, the register's own upper half stays beneath it; 3, its lower bytes stay.
logic [1:0] ivlast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_ivlast_break=%d", ivlast_break_sim)) ivlast_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] iv_gr = {32{iv_pre[16]}} & (as_src | as_dst | as_af);
`Z486_KEEP_NODE wire [31:0] iv_e  = ({32{iv_pre[30] || (iv_pre[31] && (ivsrc_break_sim == 3'd5))}} & ind_delta) |
                                    ({32{iv_pre[31] && (ivsrc_break_sim != 3'd5)}} & alu_src_hold);
// a constant, or a size in bytes or its negative (as ar_size above)
wire        iv_wsz = iv_pre[27] || iv_pre[28];
`Z486_KEEP_NODE wire iv_neg = iv_pre[28] || (iv_pre[29] && eflags[10] && (ivsrc_break_sim != 3'd2));
wire        iv_s1  = (op_size_rd == 2'd0) && (iv_pre[29] || (iv_wsz && !is_dword));                              // one byte
wire        iv_s2  = (iv_pre[29] && (op_size_rd == 2'd1)) || (iv_wsz && !is_dword && (op_size_rd != 2'd0));      // two
wire        iv_s4  = (iv_pre[29] && op_size_rd[1]) || (iv_wsz && is_dword);                                      // four
`Z486_KEEP_NODE wire [2:0] iv_c0 = iv_pre[19:17] | {iv_s4 || iv_neg, iv_s2 || (iv_neg && iv_s1), iv_s1};
`Z486_KEEP_NODE wire iv_ch = iv_pre[25] || iv_neg;                                                                // bits 30:8
wire [31:0] iv_c = {(iv_pre[26] && (ivsrc_break_sim != 3'd3)) || iv_neg, {23{iv_ch}}, iv_pre[24:20] | {5{iv_neg}}, iv_c0};
`Z486_KEEP_NODE wire [31:0] iv_br = iv_m0 | iv_m1 | iv_e | iv_c;                                                    // (ivlast)
`Z486_KEEP_NODE wire [31:0] iv_bk = {iv_br[31:16] | ({16{iv_pre[16] && alu_lanes[4] && (ivlast_break_sim != 2'd1)}} & opr_r[31:16]) |
                                                    ({16{!alu_lanes[4] || (ivlast_break_sim == 2'd2)}} & iv_gr[31:16]),
                                     iv_br[15:0]  | ({16{iv_pre[16]}} & as_opr) | ({{8{as_own[1] || (ivlast_break_sim == 2'd3)}}, {8{as_own[0] || (ivlast_break_sim == 2'd3)}}} & iv_gr[15:0])};
`Z486_KEEP_NODE wire [15:0] iv_xbk = (iv_br[31:16] | ({16{iv_pre[16] && alu_lanes[4] && (ivlast_break_sim != 2'd1)}} & opr_r[31:16]) |
                                                     ({16{!alu_lanes[4] || (ivlast_break_sim == 2'd2)}} & iv_gr[31:16])) & ~{16{iv_m16 && (ivsrc_break_sim != 3'd4)}};
// synthesis translate_off
wire [31:0] p2i_ivl_gb  = {32{iv_pre[16]}} & {alu_lanes[4] ? opr_r[31:16] : (as_src[31:16] | as_dst[31:16] | as_af[31:16]),                                   // the former gates
                                              as_opr[15:8] | ({8{as_own[1]}} & (as_src[15:8] | as_dst[15:8] | as_af[15:8])),
                                              as_opr[7:0]  | ({8{as_own[0]}} & (as_src[7:0]  | as_dst[7:0]  | as_af[7:0]))};
wire [31:0] p2i_ivl_old = iv_m0 | iv_m1 | p2i_ivl_gb | iv_e | iv_c;
longint     p2i_ivl_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n && (^{iv_pre, alu_src_pre} !== 1'bx)) begin
    if ((iv_bk !== p2i_ivl_old) || (iv_xbk !== (p2i_ivl_old[31:16] & ~{16{iv_m16 && (ivsrc_break_sim != 3'd4)}})))
        $fatal(1, "P2I IVLAST MISMATCH: the second operand of a word's address %08x, its upper half for the linear one %04x, before %08x (a register %b, OPR_R's bytes %b, 16-bit %b)",
               iv_bk, iv_xbk, p2i_ivl_old, iv_pre[16], alu_lanes, iv_m16);
    if (exec && iv_pre[16] && (alu_lanes == 5'd0))                  p2i_ivl_n[0] <= p2i_ivl_n[0] + 1;
    if (exec && iv_pre[16] && alu_src_pre[2])                       p2i_ivl_n[1] <= p2i_ivl_n[1] + 1;
    if (exec && iv_pre[16] && !alu_src_pre[2] && (alu_lanes != 5'd0)) p2i_ivl_n[2] <= p2i_ivl_n[2] + 1;
end
final $display("[data_unit] ivlast coverage: words whose address takes a register second %0d, OPR_R %0d, the register of the load just ended %0d", p2i_ivl_n[0], p2i_ivl_n[1], p2i_ivl_n[2]);
// synthesis translate_on
assign iv_b  = iv_bk;
assign iv_xb = iv_xbk;
// synthesis translate_off
wire [31:0] p2i_wrw_old = read_memory_write_source(source_live);
longint p2i_ps_n[3];
initial for (int k = 0; k < 3; k++) p2i_ps_n[k] = 0;
always @(posedge clk) if (reset_n && exec) begin
    if (dest == DEST_PROTUN) p2i_ps_n[0] <= p2i_ps_n[0] + 1;
    if ((dest == DEST_PROTUN) && ((source_live == SRC_DSTREG) || (source_live == SRC_SRCREG))) p2i_ps_n[1] <= p2i_ps_n[1] + 1;
    if ((dest == DEST_CS) || (dest == DEST_USTEP_TASK_CS)) p2i_ps_n[2] <= p2i_ps_n[2] + 1;
    if ((dest == DEST_PROTUN) && (protection_source_value !== read_protection_source(source_live, source_value_live)))
        $fatal(1, "P2I PROTSRC MISMATCH: source %02x for the protection unit %08x, before %08x", source_live, protection_source_value,
               read_protection_source(source_live, source_value_live));
    if (((dest == DEST_CS) || (dest == DEST_USTEP_TASK_CS)) && (cs_source_value !== read_cs_source(source_live, source_value_live)))
        $fatal(1, "P2I PROTSRC MISMATCH: source %02x for CS %04x, before %04x", source_live, cs_source_value,
               read_cs_source(source_live, source_value_live));
end
final $display("[z486] protsrc coverage: words that write PROTUN %0d, from a register that the instruction names %0d, words that write CS %0d",
               p2i_ps_n[0], p2i_ps_n[1], p2i_ps_n[2]);
// synthesis translate_on
// P2i Lab (shset, timing only, 2026-12-18): the shifter's operand for a SHIFT1 word (its setup: the sign, RCL, RCR, SHLD, SHRD). It
// took the word's first operand whole, behind the choice among all sources; the register that COUNTR names came last, though no
// SHIFT1 word names it: these words read DSTREG (0ED 0F9 0FC 0FF 102 105), OPR_R (110 120 126), all ones (0F3 117) or SIGMA
// (0F6 11A). The shifter uses this operand in no other word. Check "P2I SHSET MISMATCH". +p2i_shset_break=N (simulation only, broken
// versions for it): 1, a register's bytes not taken from a load that has just ended; 2, no all ones; 3, no SIGMA.
logic [1:0] shset_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_shset_break=%d", shset_break_sim)) shset_break_sim = 2'd0;
// synthesis translate_on
wire [4:0]  sd_lanes = src_pre[7] ? 5'b11001 : (src_pre[6] && (shset_break_sim != 2'd1)) ? rl_src_dst : 5'd0;
`Z486_KEEP_NODE wire        sd_ones = (source_live == SRC_NEG1)  && (shset_break_sim != 2'd2);
`Z486_KEEP_NODE wire        sd_sig  = (source_live == SRC_SIGMA) && (shset_break_sim != 2'd3);
`Z486_KEEP_NODE wire [31:0] sd_reg  = (src_pre[6] ? rs_src_dst : 32'd0) | ({32{sd_sig}} & sigma) | {32{sd_ones}};
`Z486_KEEP_NODE wire [15:0] sd_opr  = {(sd_lanes[2] ? opr_r[7:0] : 8'd0) | (sd_lanes[3] ? opr_r[15:8] : 8'd0),
                                       (sd_lanes[0] ? opr_r[7:0] : 8'd0) | (sd_lanes[1] ? opr_r[15:8] : 8'd0)};
`Z486_KEEP_NODE wire [1:0]  sd_own  = {!sd_lanes[2] && !sd_lanes[3], !sd_lanes[0] && !sd_lanes[1]};
wire [31:0] sh_dst = {sd_lanes[4] ? opr_r[31:16] : sd_reg[31:16],
                      sd_opr[15:8] | ({8{sd_own[1]}} & sd_reg[15:8]),
                      sd_opr[7:0]  | ({8{sd_own[0]}} & sd_reg[7:0])};
// synthesis translate_off
longint p2i_shset_n [0:4];
longint p2i_shset_ld = 0;                // (brkcov) first words with a register's bytes from a load that has just ended
initial for (int k = 0; k < 5; k++) p2i_shset_n[k] = 0;
wire [2:0] p2i_shset_k = (source_live == SRC_DSTREG) ? 3'd0 : (source_live == SRC_OPR_R) ? 3'd1 : (source_live == SRC_NEG1) ? 3'd2 :
                         (source_live == SRC_SIGMA) ? 3'd3 : 3'd4;
always @(posedge clk)
    if (reset_n && exec && ((aluop == ALUJMP_SHIFT1) || (shift_sigma_sel == 2'd1))) begin
        p2i_shset_n[p2i_shset_k] = p2i_shset_n[p2i_shset_k] + 1;
        if (!src_pre[7] && src_pre[6] && (rl_src_dst != 5'd0)) p2i_shset_ld = p2i_shset_ld + 1;
        if (sh_dst !== alu_dst)
            $fatal(1, "P2I SHSET MISMATCH: a shift's first operand %08x, by the choice among all sources %08x (source %02x lanes %b)",
                   sh_dst, alu_dst, source_live, sd_lanes);
    end
final $display("[data_unit] shset coverage: first words of shifts with DSTREG %0d, OPR_R %0d, all ones %0d, SIGMA %0d, another %0d; with a register's bytes from a load that has just ended %0d",
               p2i_shset_n[0], p2i_shset_n[1], p2i_shset_n[2], p2i_shset_n[3], p2i_shset_n[4], p2i_shset_ld);
// synthesis translate_on
// synthesis translate_off
// P2I SRCSEL: the source field's early decode, the first operand as it was selected before, and nothing from the former selection for
// what is put in beside it
wire        p2i_ss_irf = (source_live == SRC_IRF);
wire        p2i_ss_ah  = (source_live == SRC_eDX_AH) && (op_size_src == 2'd0);
wire [31:0] p2i_ss_rd  = gpr_ld(p2i_ss_irf ? countr[2:0] : p2i_ss_ah ? 3'd0 : source_live[2:0]);
wire        p2i_ss_dw  = (source_live[5:3] == 3'd0) || (source_live == SRC_eCX) || op_size_src[1];
wire        p2i_ss_by  = !p2i_ss_dw && !p2i_ss_irf && (op_size_src == 2'd0);
wire [31:0] p2i_ss_own = {p2i_ss_dw ? p2i_ss_rd[31:16] : 16'd0, p2i_ss_by ? 8'd0 : p2i_ss_rd[15:8],
                          p2i_ss_ah ? p2i_ss_rd[15:8] : p2i_ss_rd[7:0]};
wire [31:0] p2i_ss_old = opr_put((source_live == SRC_MDTMP)  ? muldiv_result :
                                 (source_live == SRC_DSTREG) ? rs_src_dst :
                                 (source_live == SRC_SRCREG) ? rs_src_src :
                                 source_is_factored_gpr(source_live) ? p2i_ss_own : read_source(source_live),
                                 (source_live == SRC_OPR_R)  ? 5'b11001 :
                                 (source_live == SRC_DSTREG) ? rl_src_dst :
                                 (source_live == SRC_SRCREG) ? rl_src_src :
                                 source_is_factored_gpr(source_live) ? sf_lanes : 5'd0);
longint p2i_ss_n [0:4] = '{default: 0};
always @(posedge clk)
    if (reset_n && exec) begin
        if ((src_pre !== {source_live == SRC_OPR_R, source_live == SRC_DSTREG, source_live == SRC_SRCREG, source_live == SRC_MDTMP,
                          source_is_factored_gpr(source_live) && (source_live != SRC_DSTREG) && (source_live != SRC_SRCREG),
                          source_live == SRC_IRF, source_live == SRC_eDX_AH, (source_live[5:3] == 3'd0) || (source_live == SRC_eCX)}) ||
            ((src_pre[7:3] != 5'd0) && (ss_tree !== 32'd0)) || (source_value_live !== p2i_ss_old))
            $fatal(1, "P2I SRCSEL MISMATCH: source %02x (early %b): %08x, before %08x (own %08x tree %08x lanes %b)", source_live, src_pre,
                   source_value_live, p2i_ss_old, p2i_ss_own, ss_tree, src_lanes);
        if (src_pre[6]) p2i_ss_n[0] <= p2i_ss_n[0] + 1;
        if (src_pre[5]) p2i_ss_n[1] <= p2i_ss_n[1] + 1;
        if (src_pre[4]) p2i_ss_n[2] <= p2i_ss_n[2] + 1;
        if (src_pre[3]) p2i_ss_n[3] <= p2i_ss_n[3] + 1;
        if (src_pre[2]) p2i_ss_n[4] <= p2i_ss_n[4] + 1;
    end
final $display("[data_unit] srcsel coverage: DSTREG %0d, SRCREG %0d, a product or quotient %0d, the word's own register %0d, by COUNTR %0d",
               p2i_ss_n[0], p2i_ss_n[1], p2i_ss_n[2], p2i_ss_n[3], p2i_ss_n[4]);
// P2I ALUSRC: the second operand as it was selected before (alusrc), where it is read; and who reads it in a word of the x87's port.
wire [31:0] p2i_as_old0 = opr_put((alu_source_live[5:3] == 3'd0)     ? gpr_ld(alu_source_live[2:0]) :                            // (alucpy)
                                  (alu_source_live == ALUSRC_DSTREG) ? rs_alu_dst :
                                  (alu_source_live == ALUSRC_SRCREG) ? rs_alu_src :
                                  (alu_source_live == ALUSRC_SIGMA)  ? sigma : read_alu_source(alu_source_live), alu_lanes);
wire [31:0] p2i_as_old  = (fpu_f8 && (alusrc_break_sim != 2'd3)) ? 32'h8000_00f8 : p2i_as_old0;
integer p2i_as_n [0:3];
initial for (int k = 0; k < 4; k++) p2i_as_n[k] = 0;
always @(posedge clk)
    if (reset_n && exec) begin
        if ((alu_src_pre !== {alu_source_live == ALUSRC_OPR_R, alu_source_live == ALUSRC_DSTREG, alu_source_live == ALUSRC_SRCREG}) ||
            (alu_src !== p2i_as_old))
            $fatal(1, "P2I ALUSRC MISMATCH: source %02x (early %b) port %b: %08x, before %08x (SRCREG %08x DSTREG %08x lanes %b OPR_R %08x)",
                   alu_source_live, alu_src_pre, fpu_f8, alu_src, p2i_as_old, rs_alu_src, rs_alu_dst, alu_lanes, opr_r);
        if (fpu_f8 && ((alu_source_live != ALUSRC_SIGMA) || (aluop == ALUJMP_LDCNTR)))
            $fatal(1, "P2I ALUSRC MISMATCH: a word of the x87's port with source %02x, operation %02x", alu_source_live, aluop);
        if (alu_src_pre[0]) p2i_as_n[0] <= p2i_as_n[0] + 1;
        if (alu_src_pre[1]) p2i_as_n[1] <= p2i_as_n[1] + 1;
        if (alu_lanes != 5'd0) p2i_as_n[2] <= p2i_as_n[2] + 1;
        if (fpu_f8) p2i_as_n[3] <= p2i_as_n[3] + 1;
    end
final $display("[data_unit] alusrc coverage: SRCREG %0d, DSTREG %0d, a loaded word's bytes %0d, the x87's port %0d",
               p2i_as_n[0], p2i_as_n[1], p2i_as_n[2], p2i_as_n[3]);
// synthesis translate_on

//=============================================================================
// Internal registers and architectural GPR writeback
//=============================================================================

// P2i Lab (dlptr, timing only, 2026-12-23): THE X87 POINTERS OF A DIRECT LOAD WAIT A CLOCK. An m32 operand that comes as a direct load (dl) wrote
// FIP, FCS and FDS, FDP, FOP and TMPF in the clock of its double word, and that it comes is the last answer of the L1, of the segment's limit
// and of the branch before it: 139 registers behind it, among the slow paths of four compiles in six. Now what it writes is taken in every
// clock (dlp_r, from registers), the answer alone goes into one register (dlp_go_r), and the pointers follow a clock later, in front of what a
// younger word writes there itself. Nobody reads them in that clock: it is at best the next instruction's first word, and none of these
// reads a pointer or TMPF (only a double fault's does, 83F, behind the first fault's words). Check "P2I DLPTR": the former registers.
// +p2i_dlptr_break=N (simulation only, broken versions for it): 1, the next instruction's values; 2, the older write goes over a younger one.
logic [1:0] dlptr_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_dlptr_break=%d", dlptr_break_sim)) dlptr_break_sim = 2'd0;
// synthesis translate_on
logic         dlp_go_r;
logic [106:0] dlp_r;
wire  [106:0] dlp_n = {tmpeip, x87_mem_sel, cs, ind, instr.fop};
wire  [106:0] dlp_w = (dlptr_break_sim == 2'd1) ? dlp_n : dlp_r;
always_ff @(posedge clk) begin
    dlp_go_r <= reset_n && x87_dl_commit;
    dlp_r    <= dlp_n;
end

// P2i Lab (ptrlast, timing only, both cores, 2026-12-24): THE X87'S POINTERS AND TMPF: WHETHER THE WORD RUNS COMES LAST. The stall stood in front of the
// decode of the word's destination and of the choice among up to eight sources: four gates behind it for 139 registers. What the word would
// write is made as if it ran (pt_*); that it runs opens the registers (pt_en) and holds back a direct load's pointers (pt_dl: an x87 m32 form that
// went as a direct load, dl, one clock behind its operand, dlptr), which go in under what a younger word writes. The same values in every clock:
// check "P2I PTRLAST" against the former statements. +p2i_ptrlast_break=N (simulation only, broken versions for it): 1, a word that waits writes too; 2,
// FNINIT and FNSAVE do not clear them; 3, a routine's store keeps the last FOP.
//  - a register form that went directly: FIP, FDS = DS, FDP = 0 (fptr: the 4CE/4CF/4D0 moves of the original routine); DEST_X87_RECREG: the same without TMPF
//  - a memory form (the store routine's moves, and the load routine's, 531-534): FIP, FDS:FCS, FDP, FOP, TMPF. 502 / 532 / 56B (DEST_X87_RECMEM): FSVeIP and
//    OPROFF have their own words in these routines
//  - 487 (DEST_X87_FOPIMG): the image's FOP word as read (FIP 19:16 or 31:16 << 12 | FOP). (488-48D still make TMPF from it as the 80386 did, but a 32-bit
//    image's FOP 7:0 is lost there.) 49D (DEST_X87_FOPHI): the word after FIP (FCS; in a 32-bit image FOP << 16 | FCS)
logic [1:0] ptrlast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_ptrlast_break=%d", ptrlast_break_sim)) ptrlast_break_sim = 2'd0;
// synthesis translate_on
wire        pt_m   = x87_mem_ns;
wire        pt_r   = x87_reg_ns && !x87_mem_ns;
wire        pt_w   = !x87_reg_ns && !x87_mem_ns;                                              // what the destination field says counts
`Z486_KEEP_NODE wire pt_rr  = pt_w && (dest == DEST_X87_RECREG) && !x87_fop_fninit && !x87_fop_keep;
`Z486_KEEP_NODE wire pt_rm  = pt_w && (dest == DEST_X87_RECMEM);
`Z486_KEEP_NODE wire pt_cl  = pt_w && (((dest == DEST_X87_RECREG) && x87_fop_fninit) || ((dest == DEST_X87_SAVECLR) && x87_fop_fnsave)) &&
                              (ptrlast_break_sim != 2'd2);
`Z486_KEEP_NODE wire pt_eq  = pt_w && (dest == DEST_FSVeIP);
`Z486_KEEP_NODE wire pt_cq  = pt_w && (dest == DEST_CSOPCD);
`Z486_KEEP_NODE wire pt_oq  = pt_w && (dest == DEST_OPROFF);
`Z486_KEEP_NODE wire pt_tq  = pt_w && (dest == DEST_TMPF);
`Z486_KEEP_NODE wire pt_fq  = pt_w && (dest == DEST_X87_FOPIMG);
`Z486_KEEP_NODE wire pt_fh  = pt_w && (dest == DEST_X87_FOPHI);
wire        pt_fi  = pt_m || pt_r || pt_rr || (pt_rm && (ptrlast_break_sim != 2'd3));
// {FSVeIP, CSOPCD, OPROFF, FOP, TMPF}: the word names the register; it writes it; a direct load's value stays out
`Z486_KEEP_NODE wire [4:0] pt_any = {pt_m || pt_r || pt_rr || pt_cl || pt_eq, pt_m || pt_r || pt_rr || pt_rm || pt_cl || pt_cq,
                                     pt_m || pt_r || pt_rr || pt_cl || pt_oq, pt_fi || pt_cl || pt_fq || pt_fh, pt_m || pt_r || pt_tq};
wire [4:0]  pt_run = {5{exec || (ptrlast_break_sim == 2'd1)}} & pt_any;
wire [4:0]  pt_en  = pt_run | {5{dlp_go_r}};
`Z486_KEEP_NODE wire [4:0] pt_dl = {5{dlp_go_r}} & ~(pt_run & {5{dlptr_break_sim != 2'd2}});
// (the values from registers first; the word's operand and a direct load's in the last gate)
`Z486_KEEP_NODE wire [31:0] pt_ep = {32{pt_m || pt_r || pt_rr}} & tmpeip;
`Z486_KEEP_NODE wire [31:0] pt_cp = {({16{pt_m || pt_rm}} & x87_mem_sel) | ({16{pt_r || pt_rr}} & ds), {16{pt_m || pt_rm || pt_r || pt_rr}} & cs};
`Z486_KEEP_NODE wire [31:0] pt_op = {32{pt_m}} & ind;
`Z486_KEEP_NODE wire [10:0] pt_fp = {11{pt_fi}} & instr.fop;
wire [31:0] pt_e = pt_dl[4] ? dlp_w[106:75] : (({32{pt_eq}} & dest_value) | pt_ep);
wire [31:0] pt_c = pt_dl[3] ? dlp_w[74:43]  : (({32{pt_cq}} & dest_value) | pt_cp);
wire [31:0] pt_o = pt_dl[2] ? dlp_w[42:11]  : (({32{pt_oq}} & dest_value) | pt_op);
wire [10:0] pt_f = pt_dl[1] ? dlp_w[10:0]   : (({11{pt_fq}} & dest_value[10:0]) | ({11{pt_fh && instr.data32}} & dest_value[26:16]) | pt_fp);
wire [31:0] pt_t = pt_dl[0] ? {21'd0, dlp_w[10:0]} : (({32{pt_tq}} & dest_value) | {21'd0, {11{pt_m || pt_r}} & instr.fop});
always_ff @(posedge clk)
    if (!reset_n) begin
        fsveip  <= 32'd0;
        csopcd  <= 32'd0;
        oproff  <= 32'd0;
        x87_fop <= 11'd0;
        tmpf    <= 32'd0;
    end else begin
        if (pt_en[4]) fsveip  <= pt_e;
        if (pt_en[3]) csopcd  <= pt_c;
        if (pt_en[2]) oproff  <= pt_o;
        if (pt_en[1]) x87_fop <= pt_f;
        if (pt_en[0]) tmpf    <= pt_t;
    end
// synthesis translate_off
longint p2i_ptl_n [0:3] = '{default: 0};
always @(posedge clk) begin : p2i_ptrlast
    logic [31:0] e, c, o, t;
    logic [10:0] f;
    {e, c, o, f, t} = dlp_go_r ? {dlp_w, 21'd0, dlp_w[10:0]} : {fsveip, csopcd, oproff, x87_fop, tmpf};
    if (exec) begin
        case (dest)
            DEST_TMPF:       t = dest_value;
            DEST_CSOPCD:     c = dest_value;
            DEST_FSVeIP:     e = dest_value;
            DEST_OPROFF:     o = dest_value;
            DEST_X87_FOPIMG: f = dest_value[10:0];
            DEST_X87_FOPHI:  f = instr.data32 ? dest_value[26:16] : 11'd0;
            DEST_X87_RECREG:
                if (x87_fop_fninit)     {e, c, o, f} = 107'd0;
                else if (!x87_fop_keep) {e, c, o, f} = {tmpeip, ds, cs, 32'd0, instr.fop};
            DEST_X87_RECMEM: begin c = {x87_mem_sel, cs}; f = instr.fop; end
            DEST_X87_SAVECLR: if (x87_fop_fnsave) {e, c, o, f} = 107'd0;
            default: ;
        endcase
        if (x87_reg_commit) {e, c, o, f, t} = {tmpeip, ds, cs, 32'd0, instr.fop, 21'd0, instr.fop};
        if (x87_store_commit || x87_load_commit) {e, c, o, f, t} = {tmpeip, x87_mem_sel, cs, ind, instr.fop, 21'd0, instr.fop};
        if (reset_n) begin
            if (x87_reg_commit) p2i_ptl_n[0] <= p2i_ptl_n[0] + 1;
            else if (x87_store_commit || x87_load_commit) p2i_ptl_n[1] <= p2i_ptl_n[1] + 1;
            else if (pt_any != 5'd0) p2i_ptl_n[2] <= p2i_ptl_n[2] + 1;
        end
    end else if (reset_n && (pt_any != 5'd0)) p2i_ptl_n[3] <= p2i_ptl_n[3] + 1;
    if (reset_n && ({pt_en[4] ? pt_e : fsveip, pt_en[3] ? pt_c : csopcd, pt_en[2] ? pt_o : oproff, pt_en[1] ? pt_f : x87_fop, pt_en[0] ? pt_t : tmpf} !==
                    {e, c, o, f, t}))
        $fatal(1, "P2I PTRLAST MISMATCH: the x87 pointers and TMPF become %h, before %h (word %b, destination %02x, forms %b%b, behind a direct load %b)",
               {pt_en[4] ? pt_e : fsveip, pt_en[3] ? pt_c : csopcd, pt_en[2] ? pt_o : oproff, pt_en[1] ? pt_f : x87_fop, pt_en[0] ? pt_t : tmpf},
               {e, c, o, f, t}, exec, dest, x87_reg_ns, x87_mem_ns, dlp_go_r);
end
final $display("[data_unit] ptrlast coverage: pointers of a register form %0d, of a memory form %0d, by a word %0d; clocks in which such a word waited %0d", p2i_ptl_n[0],
               p2i_ptl_n[1], p2i_ptl_n[2], p2i_ptl_n[3]);
// synthesis translate_on

always_ff @(posedge clk) begin
    if (!reset_n) begin
        tmpb   <= 32'd0;
        tmpc   <= 32'd0;
        tmpd   <= 32'd0;
        tmpe   <= 32'd0;
        opr_w  <= 32'd0;
    end else if (exec) begin
        // P2i Lab (fmv): REP MOVS's short loop: the next source or destination, which the word before computed
        if (fmv_tmpb) tmpb <= sigma;
        if (fmv_tmpc || scd_ok) tmpc <= sigma;             // (scd: scd_ok)
        if (scd_hit) tmpc[1:0] <= scd_idx;                 // P2i Lab (scd): TMPC was at the start of the double word
        case (dest)
            DEST_TMPB:   tmpb   <= dest_value;
            DEST_TMPC:   tmpc   <= dest_value;
            DEST_TMPD:   tmpd   <= dest_value;
            DEST_TMPE:   tmpe   <= dest_value;
            DEST_TMPG:   tmpg   <= dest_value;
            DEST_TMPH:   tmph   <= dest_value;
            DEST_OPR_W:  opr_w  <= dest_value;
            default: ;                                             // (ptrlast: the x87's pointers and TMPF, above)
        endcase

        if (aluop == ALUJMP_PTSELE && !gate_detect)
            tmph <= alu_dst;

        if (gate_detect) begin
            tmpb <= desc_raw_hi;
            tmph <= {16'd0, tmpc[31:16]};
            tmpg <= {desc_raw_hi[31:16], tmpc[15:0]};
        end

        if (muldiv_tmpb_write)
            tmpb <= muldiv_tmpb_value;

`ifdef P2I_CORE_FAST
        // P2i Lab (fmul, the Fast core, 2026-12-05): FMUL_LD, the first word of the fast IMUL /
        // MUL register forms (B10, B18, B20), loads TMPB, the multiplier, from its ALU source
        // (SRCREG, DSTREG or EAX) beside the MDTMP write of its destination field, so that
        // FMUL_GO can start the DSP in the next word (mul_div.sv).
        if (aluop == ALUJMP_FMUL_LD)
            tmpb <= alu_src;
`endif

        // P2i Lab: the last word of a descriptor load's skipped tail (5D9).
        if (ldf_commit)
            tmpc <= opr_r;
    end
    // P2i Lab (fst): the element that REP STOS has just written, in every place of a double word: what its short loop writes (z486.sv)
    if (reset_n && fst_rep)
        opr_w[31:8] <= (op_size == 2'd0) ? {3{opr_w[7:0]}} : (op_size == 2'd1) ? {opr_w[15:0], opr_w[15:8]} : opr_w[31:8];
end
// synthesis translate_off
// P2I DLPTR: the former registers {FIP, FDS FCS, FDP, FOP, TMPF}, from the first direct load on (it writes them all); and no reader in the clock between
logic [138:0] p2i_ptr = '0;
logic         p2i_ptr_on = 1'b0;
longint       p2i_ptr_n = 0, p2i_ptr_y = 0;
always @(posedge clk) begin : p2i_dlptr
    logic [31:0] e, c, o, t;
    logic [10:0] f;
    if (reset_n && p2i_ptr_on && ((dlp_go_r ? {dlp_w, 21'd0, dlp_w[10:0]} : {fsveip, csopcd, oproff, x87_fop, tmpf}) !== p2i_ptr))
        $fatal(1, "P2I DLPTR MISMATCH: the x87 pointers and TMPF %h, before %h (behind a direct load %b)",
               dlp_go_r ? {dlp_w, 21'd0, dlp_w[10:0]} : {fsveip, csopcd, oproff, x87_fop, tmpf}, p2i_ptr, dlp_go_r);
    if (reset_n && dlp_go_r && exec && (aluop[6:3] != 4'b1110) &&                           // (a long jump's target stands in the source field)
        ((source_field == SRC_TMPF) || (source_field == SRC_CSOPCD) || (source_field == SRC_OPROFF) || (source_field == SRC_FSVeIP) ||
         (source_field == SRC_X87_CSFOP) || (source_field == SRC_X87_FOPRAW)))
        $fatal(1, "P2I DLPTR MISMATCH: a word reads an x87 pointer or TMPF (source %02x) in the clock behind a direct load's end", source_field);
    {e, c, o, f, t} = p2i_ptr;
    if (exec) begin
        case (dest)
            DEST_TMPF:       t = dest_value;
            DEST_CSOPCD:     c = dest_value;
            DEST_FSVeIP:     e = dest_value;
            DEST_OPROFF:     o = dest_value;
            DEST_X87_FOPIMG: f = dest_value[10:0];
            DEST_X87_FOPHI:  f = instr.data32 ? dest_value[26:16] : 11'd0;
            DEST_X87_RECREG:
                if (x87_fop_fninit)     {e, c, o, f} = 107'd0;
                else if (!x87_fop_keep) {e, c, o, f} = {tmpeip, ds, cs, 32'd0, instr.fop};
            DEST_X87_RECMEM: begin c = {x87_mem_sel, cs}; f = instr.fop; end
            DEST_X87_SAVECLR: if (x87_fop_fnsave) {e, c, o, f} = 107'd0;
            default: ;
        endcase
        if (x87_reg_commit) {e, c, o, f, t} = {tmpeip, ds, cs, 32'd0, instr.fop, 21'd0, instr.fop};
        if (x87_store_commit || x87_load_commit) {e, c, o, f, t} = {dlp_n, 21'd0, instr.fop};
    end
    if (x87_dl_commit) {e, c, o, f, t} = {dlp_n, 21'd0, instr.fop};
    p2i_ptr <= {e, c, o, f, t};
    p2i_ptr_on <= reset_n && (p2i_ptr_on || x87_dl_commit);
    if (reset_n && x87_dl_commit) p2i_ptr_n <= p2i_ptr_n + 1;
    if (reset_n && dlp_go_r && exec && (x87_reg_commit || x87_store_commit || x87_load_commit || (dest == DEST_TMPF))) p2i_ptr_y <= p2i_ptr_y + 1;
end
final $display("[data_unit] dlptr coverage: direct loads of an x87 operand %0d, a younger word writes a pointer or TMPF in the clock behind one %0d",
               p2i_ptr_n, p2i_ptr_y);
always @(posedge clk)
    if (reset_n && x87_dl_commit && (exec || x87_reg_commit || x87_store_commit || x87_load_commit))
        $fatal(1, "P2I DL MISMATCH: the pointers of an x87 operand's load beside a microcode word (%b %b %b %b)", exec, x87_reg_commit,
               x87_store_commit, x87_load_commit);
// synthesis translate_on

// P2i Lab (dulast, timing only, 2026-12-23): THE ISSUE AND THE STALL COME LAST in what waits for the register file and in the microcode's flags.
// A shift's result had the stall two gates in front of its enable. A held load's register, size and form asked whether the next instruction
// issues, though they count only beside its valid bit: now every clock that goes on takes them, and the valid bits alone ask, in their one gate
// (an issue means neither a stall nor a fault: z486.sv i_issue). uc_flags (below): both values are made and the issue chooses; a bit test's carry
// enters there too. Check "P2I DULAST": the former conditions, what a held load names, and the former flags, in every clock.
// +p2i_dulast_break=N (simulation only, broken versions for it): 1, a shift's result is lost beside an issue; 2, a held load without
// the issue; 3, the flags of a shift that ends beside an issue are lost; 4, a bit test's carry is.
logic [2:0] dulast_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_dulast_break=%d", dulast_break_sim)) dulast_break_sim = 3'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire       shr_own = recipe_rni_nk && shift_exec_ns && (recipe_state.commit_sel == RECIPE_COMMIT_SHIFT);        // (mwnk)
`Z486_KEEP_NODE wire       mw_own  = recipe_rni_nk && shift_exec_ns && (recipe_state.commit_sel == RECIPE_COMMIT_MEM);
`Z486_KEEP_NODE wire [7:0] mw_hot  = {8{mw_own}} & (8'b1 << ((op_size == 2'd0) ? {1'b0, dst_reg_sel_r[1:0]} : dst_reg_sel_r));
wire                       shr_we  = shr_own && pipeline_advance && !(instr_start && (dulast_break_sim == 3'd1));
wire                       mw_iss  = instr_start || (dulast_break_sim == 3'd2);
always_ff @(posedge clk)
    if (shr_we) recipe_shift_data <= shift_result;

// Deferred recipe commits are Data Unit writeback state. Chain control observes
// the compact pending descriptors for dependency checks and D2 forwarding.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        recipe_shift_write <= '0;
        recipe_shift_widx <= 3'd0;
        pend_shift_mask_r <= 8'h00;
        recipe_memory_write <= '0;
        recipe_memory_dst_onehot <= 8'd0;
        recipe_memory_mode <= EA_FWD_D;
    end else if (pipeline_advance) begin
        recipe_memory_write.valid <= mw_own && mw_iss;                                  // (dulast: the rest counts only beside it)
        recipe_memory_write.dst <= dst_reg_sel_r;
        recipe_memory_write.size <= op_size;
        recipe_memory_dst_onehot <= 8'b1 << ((op_size == 2'd0)
                                           ? {1'b0, dst_reg_sel_r[1:0]}
                                           : dst_reg_sel_r);
        recipe_memory_mode <= (op_size == 2'd0)
                            ? (dst_reg_sel_r[2] ? EA_FWD_BHI : EA_FWD_BLO)
                            : (op_size == 2'd1 ? EA_FWD_W : EA_FWD_D);

        recipe_shift_write.valid <= recipe_rni_nk && exec && !recipe_commit_cancel &&                      // (mwnk)
                                  (recipe_state.commit_sel == RECIPE_COMMIT_SHIFT);
        pend_shift_mask_r <= (recipe_rni_nk && exec && !recipe_commit_cancel && (recipe_state.commit_sel == RECIPE_COMMIT_SHIFT))    // (hzmask, mwnk)
                             ? (8'h01 << {dst_reg_sel_r[2] && ((op_size != 2'd0) || (hzmask_break_sim == 2'd1)), dst_reg_sel_r[1:0]}) : 8'h00;
        if (recipe_rni_nk && exec &&                                                                        // (mwnk)
            (recipe_state.commit_sel == RECIPE_COMMIT_SHIFT)) begin
            recipe_shift_write.dst <= dst_reg_sel_r;
            recipe_shift_write.size <= op_size;
            recipe_shift_widx <= (op_size == 2'd0)
                               ? {1'b0, dst_reg_sel_r[1:0]}
                               : dst_reg_sel_r;
        end
    end
end

// P2i Lab (timing study 8, memfwd): pend_mem_mask_r, with the reset and the enable of
// recipe_memory_write.valid and recipe_memory_dst_onehot above: valid takes cond && !cancel and
// onehot its new value whenever cond holds, so their AND is (cond && !cancel) ? new onehot : 0
// after each enabled edge and holds otherwise. The forwarding selects of gpr_ex_view then start
// at a flop, as pend_load_mask's do. Check MEMFWD below.
always_ff @(posedge clk) begin
    if (!reset_n)
        pend_mem_mask_r <= 8'd0;
    else if (pipeline_advance)
        pend_mem_mask_r <= mw_hot & {8{mw_iss}};                                        // (dulast)
end
// (pmeq) the mask's bits for the two registers that the instruction names, loaded with it: only an issue sets it, and it brings their numbers
wire       pmq_i2 = dst_reg_sel_r[2] && (op_size != 2'd0);                                 // the load's register: {pmq_i2, dst_reg_sel_r[1:0]}
`Z486_KEEP_NODE wire [3:0] pmq_eq = {({pmq_i2, dst_reg_sel_r[1:0]} == next_instr.src_reg_sel) ||
                                         ((pmeq_break_sim == 2'd1) && (dst_reg_sel_r[1:0] == next_instr.src_reg_sel[1:0])),
                                     {pmq_i2, dst_reg_sel_r[1:0]} == {pmeq_break_sim == 2'd2, next_instr.src_reg_sel[1:0]},
                                     {pmq_i2, dst_reg_sel_r[1:0]} == next_instr.dst_reg_sel,
                                     {pmq_i2, dst_reg_sel_r[1:0]} == {pmeq_break_sim == 2'd2, next_instr.dst_reg_sel[1:0]}};
always_ff @(posedge clk)
    if (!reset_n)
        {pmq_src_w, pmq_src_b, pmq_dst_w, pmq_dst_b} <= 4'd0;
    else if (pipeline_advance)
        {pmq_src_w, pmq_src_b, pmq_dst_w, pmq_dst_b} <= pmq_eq & {4{mw_own && mw_iss}};
// synthesis translate_off
// P2I DULAST: the former conditions; and what the former registers named beside a held load
logic [2:0] p2i_mw_dst;
logic [1:0] p2i_mw_size;
logic [1:0] p2i_mw_mode;
longint     p2i_dul_n [0:3];             // shifts' results, held loads, clocks that go on without one beside a word of its kind, bit tests
initial for (int k = 0; k < 4; k++) p2i_dul_n[k] = 0;
wire p2i_mw_old = recipe_rni && exec && instr_start && (recipe_state.commit_sel == RECIPE_COMMIT_MEM);
always @(posedge clk) begin
    if (reset_n) begin
        if (shr_we !== (pipeline_advance && recipe_rni && exec && (recipe_state.commit_sel == RECIPE_COMMIT_SHIFT)))
            $fatal(1, "P2I DULAST MISMATCH: a shift's result is taken %b (stall %b, the word runs %b, its instruction ends %b)", shr_we, !pipeline_advance,
                   exec, recipe_rni);
        if (pipeline_advance && ((mw_own && mw_iss) !== (p2i_mw_old && !recipe_commit_cancel)))
            $fatal(1, "P2I DULAST MISMATCH: a load's write is held %b, before %b (an issue %b, a fault %b)", mw_own && mw_iss,
                   p2i_mw_old && !recipe_commit_cancel, instr_start, recipe_commit_cancel);
        if (recipe_memory_write.valid && ({recipe_memory_write.dst, recipe_memory_write.size, recipe_memory_mode} !== {p2i_mw_dst, p2i_mw_size, p2i_mw_mode}))
            $fatal(1, "P2I DULAST MISMATCH: a held load's register %0d size %0d form %0d, before %0d %0d %0d", recipe_memory_write.dst,
                   recipe_memory_write.size, recipe_memory_mode, p2i_mw_dst, p2i_mw_size, p2i_mw_mode);
        if (shr_we) p2i_dul_n[0] <= p2i_dul_n[0] + 1;
        if (pipeline_advance && mw_own && mw_iss)  p2i_dul_n[1] <= p2i_dul_n[1] + 1;
        if (pipeline_advance && mw_own && !mw_iss) p2i_dul_n[2] <= p2i_dul_n[2] + 1;
        if (!instr_start && exec && (aluop == ALUJMP_BITTST)) p2i_dul_n[3] <= p2i_dul_n[3] + 1;
    end
    if (pipeline_advance && p2i_mw_old) begin
        p2i_mw_dst  <= dst_reg_sel_r;
        p2i_mw_size <= op_size;
        p2i_mw_mode <= (op_size == 2'd0) ? (dst_reg_sel_r[2] ? EA_FWD_BHI : EA_FWD_BLO) : (op_size == 2'd1 ? EA_FWD_W : EA_FWD_D);
    end
end
always @(posedge clk)
    if (reset_n && (^{recipe_memory_write.valid, recipe_memory_dst_onehot} !== 1'bx) &&
        (pend_mem_mask_r !== (recipe_memory_write.valid ? recipe_memory_dst_onehot : 8'h00)))
        $fatal(1, "P2I MEMFWD MISMATCH: register %b, old %b (valid %b onehot %b)",
               pend_mem_mask_r, recipe_memory_write.valid ? recipe_memory_dst_onehot : 8'h00,
               recipe_memory_write.valid, recipe_memory_dst_onehot);
// synthesis translate_on

// P2i Lab (shcesp, timing only, 2026-12-22): a held shift of SP or ESP, as pend_mem_mask_r above: valid takes cond && !cancel, dst and size
// their new values whenever cond holds. The stack address's selection starts at this register. Check "P2I SHCESP" (z486.sv).
// +p2i_shcesp_break (simulation only, a broken version for it): also behind a cancelled one.
logic shcesp_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_shcesp_break")) shcesp_break_sim = 1'b1;
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n)
        recipe_shift_esp <= 1'b0;
    else if (pipeline_advance)
        recipe_shift_esp <= recipe_rni_nk && exec && (!recipe_commit_cancel || shcesp_break_sim) &&         // (mwnk)
                            (recipe_state.commit_sel == RECIPE_COMMIT_SHIFT) &&
                            (dst_reg_sel_r == (shcesp_break_sim ? 3'd5 : 3'd4)) && (op_size != 2'd0);
end

// synthesis translate_off
always_ff @(posedge clk) begin
    if (reset_n && recipe_shift_write.valid &&
        (recipe_shift_widx !== ((recipe_shift_write.size == 2'd0)
                              ? {1'b0, recipe_shift_write.dst[1:0]}
                              : recipe_shift_write.dst)))
        $fatal(1, "Deferred shift normalized destination mismatch");
end
// synthesis translate_on

// P2i Lab (sbbs, the Fast core, 2026-12-16): SBB r,r of one register that took a direct ALU load's slot
// (hardwired_control.sv pbn_sbbs, z486.sv d2_sbbs) executes in the load's write-back cycle, where the
// load's carry is made: its result is that carry in every bit, its CF and AF are the carry, OF is 0, and
// SF, ZF and PF follow from the result (flag2). An SBB that executes later (held by a stall) finds the
// load's flags in the forwarded ones: the ALU's result, as ever. SIGMA keeps the ALU's: nothing reads it
// behind a one-word instruction. +p2i_sbbs_break=N (simulation, broken versions for the checks): 1, the
// result from the flags before the load; 2, CF and AF from them. Check "P2I SBBS".
`ifdef P2I_CORE_FAST
logic       sbbs_ex_r = 1'b0;          // the instruction in execution is such an SBB
logic [3:0] sbbs_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sbbs_break=%d", sbbs_break_sim)) sbbs_break_sim = 4'd0;
// synthesis translate_on
logic       issown2_sim = 1'b0;                  // +p2i_issown_break=2 (z486.sv)
// synthesis translate_off
integer     p2i_isob;
initial if ($value$plusargs("p2i_issown_break=%d", p2i_isob)) issown2_sim = (p2i_isob == 2);
// synthesis translate_on
always_ff @(posedge clk)
    if (instr_start && !(issown2_sim && sbbs_ex_r))                              // (issown: no reset)
        sbbs_ex_r <= !next_instr.has_0f && (next_instr.opcode[7:2] == 6'b000110) &&
                     (next_instr.modrm[7:6] == 2'b11) && (next_instr.modrm[5:3] == next_instr.modrm[2:0]);
wire        sbbs_now = sbbs_ex_r && load_wb_alu_exec;
// synthesis translate_off
logic       p2i_sbbs_ref = 1'b0;                 // (issown) the former register, with the reset
longint     p2i_iso_s = 0;
always @(posedge clk) begin
    if (!reset_n) p2i_sbbs_ref <= 1'b0;
    else if (instr_start) p2i_sbbs_ref <= !next_instr.has_0f && (next_instr.opcode[7:2] == 6'b000110) &&
                                          (next_instr.modrm[7:6] == 2'b11) && (next_instr.modrm[5:3] == next_instr.modrm[2:0]);
    if (reset_n && (sbbs_now !== (p2i_sbbs_ref && load_wb_alu_exec)))
        $fatal(1, "P2I ISSOWN MISMATCH: an SBB of one register beside a load's end %b, before %b", sbbs_now, p2i_sbbs_ref && load_wb_alu_exec);
    if (reset_n && sbbs_now) p2i_iso_s <= p2i_iso_s + 1;
end
final $display("[data_unit] issown coverage: clocks of an SBB of one register beside a load's end %0d", p2i_iso_s);
// synthesis translate_on
wire        sbbs_sel = sbbs_now && (sbbs_break_sim != 4'd1);      // the result is the load's carry (gprwr, below)
wire        sbbs_flags = sbbs_now && (sbbs_break_sim != 4'd2);
// P2i Lab (shl1, the Fast core, 2026-12-29): SHL r,1 and RCL r,1 run as ADD r,r and ADC r,r (decoder.sv instr_shl1). The adder's carry and overflow
// are the shift's: the bit that goes out, and that bit against the new highest one. A shift leaves AF as it was, a rotation SF, ZF and PF
// too: AF goes round from the forwarded flags, and flag2 keeps the other three (flag2_zsp_r, as behind an AAA). Such an instruction never executes beside an ALU
// load's commit (slot2_writer does not name it: "P2I ALUSLOT2"), so there is one source of older flags. Check "P2I SHL1", on every one.
// +p2i_shl1_break=N (simulation only, broken versions for it): 1, AF is the adder's; 2, RCL writes SF, ZF and PF.
logic       shl1_ex_r = 1'b0;          // the instruction in execution is one of them
logic       rcl1_ex_r = 1'b0;          //   and it is RCL
logic [1:0] shl1_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_shl1_break=%d", shl1_break_sim)) shl1_break_sim = 2'd0;
// synthesis translate_on
always_ff @(posedge clk)
    if (instr_start) begin
        shl1_ex_r <= next_instr.shl1;
        rcl1_ex_r <= next_instr.shl1 && !next_instr.modrm[5];
    end
wire        shl1_af = shl1_ex_r && (shl1_break_sim != 2'd1);
wire        rcl1_zk = rcl1_ex_r && (shl1_break_sim != 2'd2);
// synthesis translate_off
longint p2i_sbbs_n = 0, p2i_sbbs_c = 0;
always @(posedge clk)
    if (reset_n && sbbs_now && exec && update_arch_flags) begin
        if ((dest != DEST_USTEP_ALU) || (alu_operation != ALU_SBB) || !update_carry || !alu_zsp_update ||
            alu_flags[11] || (src_reg_sel_r != dst_reg_sel_r) || !recipe_state.hardwired)
            $fatal(1, "P2I SBBS: dest %02x op %02x carry %b zsp %b of %b r%0d r%0d", dest, alu_operation,
                   update_carry, alu_zsp_update, alu_flags[11], src_reg_sel_r, dst_reg_sel_r);
        p2i_sbbs_n <= p2i_sbbs_n + 1;
        if (load_wb_alu_flags[0] != eflags_fwd[0]) p2i_sbbs_c <= p2i_sbbs_c + 1;
    end
final $display("[data_unit] sbbs coverage: SBB r,r beside an ALU load's commit %0d, the carry changed by it %0d",
               p2i_sbbs_n, p2i_sbbs_c);
// synthesis translate_on
`else
wire        sbbs_sel = 1'b0;
wire        rcl1_zk = 1'b0;            // (shl1)
`endif

// P2i Lab (gprwr, timing only, 2026-12-17): the writes of the eight registers. Their producers are those of the former
// always block (kept below as the reference, "P2I GPRWR"), in its order, where a later one is younger and wins:
//   the deferred shift, the direct load's write-back, the ROM-slot load (OPR_R), the same of a word that an interrupt
//   redirects, this word's destination, REP STOS's count, SIGMA (a POP's or LODS's register, a push's ESP).
// This word's ALU result comes last in the clock: the operand's forwarding and the adder stand in front of it. It enters each
// register by its last select; it used to pass SBB's select and the selects of every younger producer. SBB r,r beside a load
// (sbbs) gives the load's carry in every bit: one more source of the destination's data, not a select behind the ALU.
function automatic logic [31:0] gpr_lanes(
    input logic       v,
    input logic [2:0] dst,
    input logic [1:0] size
);
    // { bits 31:16, bits 15:8 from the data's bits 15:8, bits 15:8 from the data's bits 7:0, bits 7:0 }, a bit per register
    logic [7:0] one4, one8;
    logic       w, b;
    begin
        one8 = 8'd1 << dst;
        one4 = {4'd0, dst[1:0] == 2'd3, dst[1:0] == 2'd2, dst[1:0] == 2'd1, dst[1:0] == 2'd0};
        w = v && (size[1] != size[0]);
        b = v && (size == 2'd0);
        gpr_lanes = {(v && (size == 2'd2)) ? one8 : 8'd0,
                     w ? one8 : 8'd0,
                     (b && dst[2]) ? one4 : 8'd0,
                     (w ? one8 : 8'd0) | ((b && !dst[2]) ? one4 : 8'd0)};
    end
endfunction
logic [3:0] gprwr_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_gprwr_break=%d", gprwr_break_sim)) gprwr_break_sim = 4'd0;
// synthesis translate_on

// P2i Lab (gpralu, timing only, 2026-12-23): THE REGISTERS HAVE AN ALU OF THEIR OWN. Seven words write the ALU's result into a register: ADD to
// XOR with SRCREG, an immediate or a loaded value (01D, 023, 029), INC, DEC, NOT and NEG (021), LOOP's count (B5B) and two moves (003, 005). But
// the ways of all forty sources of the two operands, through the ALU and its sign extensions, ended at the registers: the longest ones into them,
// and none of these is ever used. Here the first operand is DSTREG (sh_dst, as the shifter takes it), the second one SRCREG, the immediate, the
// loaded value, 0 or ones, and there are a sum, AND, OR and XOR (NOT is XOR with ones). A move goes in as the word's value, beside the ALU (gr_mov).
// SIGMA and the flags keep the full ALU. Check "P2I GPRALU" (simulation): the full ALU's result, in every such write, and "P2I GPRWR".
// +p2i_gpralu_break=N (simulation only, broken versions for them): 1, ADC and SBB without the carry; 2, NOT does nothing; 3, the loaded value is
// left out; 4, LOOP takes nothing off its count; 5, a move goes through this ALU.
logic [2:0] gpralu_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_gpralu_break=%d", gpralu_break_sim)) gpralu_break_sim = 3'd0;
// synthesis translate_on
wire        gr_mov = gpd_pre[2] && (gpralu_break_sim != 3'd5);                            // (gpdst: of a USTEP_ALU word: its operation is PASS)

// this word's destination, but for the ALU's result
logic       dv_v;
logic [2:0] dv_dst;
logic [1:0] dv_size;
always_comb begin
    dv_v    = 1'b1;
    dv_dst  = dst_reg_sel_r;
    dv_size = op_size;
    case (dest)
        DEST_EAX: begin dv_dst = 3'd0; dv_size = 2'd2; end
        DEST_EDX: begin dv_dst = 3'd2; dv_size = 2'd2; end
`ifdef P2I_CORE_FAST
        DEST_ECX: begin dv_dst = 3'd1; dv_size = 2'd2; end                      // P2i Lab (p5): CPUID's two words
        DEST_EBX: begin dv_dst = 3'd3; dv_size = 2'd2; end
`endif
        DEST_ESP: begin dv_dst = 3'd4; dv_size = 2'd2; end
        DEST_eSP: begin dv_dst = 3'd4; dv_size = ((pe || !rmss_off_sim) && stack32) ? 2'd2 : 2'd1; end        // (rmss)
        DEST_EBP: begin dv_dst = 3'd5; dv_size = 2'd2; end
        DEST_DSTREG: ;
        DEST_SRCREG: dv_dst = src_reg_sel_r;
        DEST_AX:     begin dv_dst = 3'd0; dv_size = 2'd1; end
        DEST_BP:     begin dv_dst = 3'd5; dv_size = 2'd1; end
        DEST_eAX_AL: dv_dst = 3'd0;
        DEST_eDX_AH: dv_dst = (op_size == 2'd0) ? 3'd4 : 3'd2;
        DEST_eCX:    begin dv_dst = 3'd1; dv_size = instr.addr32 ? 2'd2 : 2'd1; end
        DEST_eSI:    begin dv_dst = 3'd6; dv_size = instr.addr32 ? 2'd2 : 2'd1; end
        DEST_eDI:    begin dv_dst = 3'd7; dv_size = instr.addr32 ? 2'd2 : 2'd1; end
        DEST_AL:     begin dv_dst = 3'd0; dv_size = 2'd0; end
        DEST_AH:     begin dv_dst = 3'd4; dv_size = 2'd0; end
        DEST_USTEP_BSWAP: begin dv_dst = src_reg_sel_r; dv_size = 2'd2; end
        DEST_USTEP_ALU:   dv_v = (sbbs_sel || gr_mov) && recipe_state.hardwired;                 // (sbbs, gpralu; gprlast: a fault, in gw_run)
        // POPA/POPAD discard the popped ESP slot (their eSP words set
        // the pointer); a task switch's IRF loads do write ESP. Index
        // 0x70-0x77 is DR0-3/TR6-7 (MOV DRn), not a GPR.
        // P2i Lab (popatss, 2026-12-24): only the words of POPA itself, which take OPR_R: a task switch by a gate behind a POPA (its opcode still stands here)
        // loads the new task's ESP from SIGMA (774). (z486.sv has the rule twice more, for the instruction behind this word's: none issues or waits beside 774.)
        // Program: h_gkc_pop1. +p2i_popatss_off (simulation): as before.
        DEST_IRF: begin
            dv_v    = (countr[5:3] != 3'b100) && (countr[6:3] != 4'b1110) &&
                      !((countr[2:0] == 3'd4) && !instr.has_0f && (instr.opcode == 8'h61) && ((source_field == SRC_OPR_R) || popatss_off_sim));
            dv_dst  = countr[2:0];
            dv_size = is_dword ? 2'd2 : 2'd1;
        end
        default: dv_v = 1'b0;
    endcase
end
// P2i Lab (bswsrc, timing only, 2026-12-17): the word's value, the end of the source tree, comes late: it enters this port by one gate,
// with byte 1's choice in it (AH..BH take bits 7:0), and what else the port writes is chosen beside it: OPR_R at an interrupt's
// entry, SIGMA, the borrow's mask (sbbs), and BSWAP's bytes, which are SRCREG's own (always a dword) and come from the shifter's
// halves, in front of the tree. They passed three gates behind it. Checks "P2I BSWSRC", "P2I GPRWR". +p2i_bswsrc_break=N (simulation
// only, broken versions for them): 1, BSWAP of ESP..EDI takes EAX..EBX; 2, an interrupt's entry keeps the word's value.
logic [1:0] bswsrc_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_bswsrc_break=%d", bswsrc_break_sim)) bswsrc_break_sim = 2'd0;
// synthesis translate_on
wire [31:0] bsw_src = (src_reg_sel_r[2] && (bswsrc_break_sim != 2'd1)) ? shvw_src_hi : shvw_src_lo;
wire        gy_bsw  = (dest == DEST_USTEP_BSWAP);
wire        gy_flg  = gpd_pre[3] && !gr_mov;                                            // (gpralu; gpdst)

// P2i Lab (gprport, 2026-12-17): the writes but the ALU's go through two ports, one for an older instruction's and one for
// this word's, instead of a merge of every producer in front of each register. One write of each kind comes in a clock:
// - older: the deferred shift and the ROM-slot load are two commits of one word. A word executes beside a direct load only in
//   that load's write-back clock, or as a direct POP's first word (vipt_load_exec_block), and its commit is valid from the
//   next clock on: it never meets a write-back in its first clock, and one that a stall holds has written already, so the
//   write-back goes first. REP STOS's count comes with an element's word, never an instruction's first: it uses this port;
// - this word's: no word that commits SIGMA (1E9, 1EE, 1F1, 1F6, the pushes, 068) has a register in its destination field,
//   and the load of a word that an interrupt redirects comes with exec = 0 (that word, 01A or 0A0, has no destination).
// A port brings a byte on bits 7:0 and on bits 15:8, for AL-BL and AH-BH. Check "P2I GPRWR" below, whole registers.
// +p2i_gprwr_break=N (simulation only, broken versions for the check): 1, the older instruction's port goes before this
// word's; 2, AH, CH, DH and BH take bits 15:8 of the ALU's result; 3, the same for the two ports; 4, REP STOS's count is left out.
// P2i Lab (gprlast, timing only, 2026-12-23): whether this word's write goes (the word runs: the stall; no fault cancels it) is the last signal of
// the clock, and it stood in front of the port's valid, the register's and the size's decode, each lane's enable and the data's choice: four or
// five gates. The lanes that the word names are made as if it ran (gl_yn, gl_an, gl_ct). That it does is one signal, gw_run (one gate behind the
// stall and the faults), which meets each lane in one gate: for the enable, and in the choice of the older write's data (gl_so), which go in when a
// waiting word names the same register. The choice between the ALU and the word's value needs no such term: without an older write the lane is only
// written when the word runs. The word's SIGMA (gpy_sig) goes by its own RNI: what else ends an instruction (an x87 answer that voids an RNI, a load's
// end) never meets one that commits SIGMA while a word runs. Checks "P2I GPRLAST" (enables and data against the former ones) and "P2I GPRWR".
// +p2i_gprlast_break=N (simulation only, broken versions for them): 1, the stall is not looked at; 2, a fault does not stop a push's ESP;
// 3, an older write loses its lane to a word that waits; 4, REP STOS's count is not written.
logic [2:0] gprlast_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_gprlast_break=%d", gprlast_break_sim)) gprlast_break_sim = 3'd0;
// synthesis translate_on
// P2i Lab (cmpd): a direct CMP / TEST writes its flags only
// P2i Lab (oldc, a correction, 2026-12-20): a load writes its register (or an operation on memory its flags) while the next instruction
// runs its first word. A fault that this word finds at once (its operand or its own bytes past the segment's limit, the segment's
// rights, INVLPG's privilege) took that write away too: the load was lost, and the fault's handler and the program behind it went on
// with the old value. Only the page fault of an older instruction's store cancels them now. (A page fault of the next instruction, for its
// operand or its own bytes, always came later: p2i_lddpf, p2i_ldipf.) The flags of such a load also go to the copy from which the fault
// routine takes EFLAGS (flag2_older_p). Check programs p2i_ldflt, p2i_oldflt. +p2i_oldc_break (simulation only, a broken version): as before.
logic       oldc_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_oldc_break")) oldc_break_sim = 1'b1;
longint p2i_oldc_n = 0;
always @(posedge clk)
    if (reset_n && recipe_commit_cancel && !older_commit_cancel && (load_wb_valid || recipe_memory_write.valid)) p2i_oldc_n <= p2i_oldc_n + 1;
final $display("[data_unit] oldc coverage: writes of an older instruction in the clock of a younger one's fault %0d", p2i_oldc_n);
// synthesis translate_on
wire        older_cancel = older_commit_cancel || (oldc_break_sim && recipe_commit_cancel);
wire        gw_ld_v = load_wb_valid && !older_cancel && !load_wb_noreg;
// A chained successor may own EX while an older hardwired load's
// pending token retires. The token is already fully qualified.
wire        gw_me_v = recipe_memory_write.valid && !older_cancel;
// REP STOS records its restartable count only after the element
// store has cleared DLY. The loop can then bypass its redundant
// COUNTR->eCX word without exposing a decremented count on a
// faulting store.
// P2i Lab: REPNE STOS too (rep_lock 1x: F2 or F3), which runs as REP STOS: with
// F3 only, a REPNE STOS whose later element faulted kept the count it started with.
wire        gw_ct   = !instr.has_0f && ((instr.opcode == 8'hAA) || (instr.opcode == 8'hAB)) &&                                // (gprlast: as if it ran)
                      instr.rep_lock[1] && (dest == DEST_eDI) && (source_field == SRC_SIGMA) && (gprwr_break_sim != 4'd4);
wire  [1:0] gpo_sel  = {!load_wb_valid && !recipe_shift_write.valid,
                        !load_wb_valid && (recipe_shift_write.valid || recipe_memory_write.valid)};
wire        gpo_vo   = (gpo_sel == 2'd0) ? gw_ld_v : (gpo_sel == 2'd1) ? 1'b1 : (gpo_sel == 2'd3) && gw_me_v;     // (gprlast: an older word's)
wire  [2:0] gpo_dst  = (gpo_sel == 2'd0) ? load_wb_dst : (gpo_sel == 2'd1) ? recipe_shift_write.dst :
                       (gpo_sel == 2'd3) ? recipe_memory_write.dst : 3'd1;
wire  [1:0] gpo_size = (gpo_sel == 2'd0) ? load_wb_size : (gpo_sel == 2'd1) ? recipe_shift_write.size :
                       (gpo_sel == 2'd3) ? recipe_memory_write.size : instr.addr32 ? 2'd2 : 2'd1;
wire [31:0] gpo_data = (gpo_sel == 2'd0) ? load_wb_commit_data : (gpo_sel == 2'd1) ? recipe_shift_data :
                       (gpo_sel == 2'd3) ? opr_r : countr;

// A younger VIPT candidate can shadow the ROM writeback slot of a
// hardwired load.  If an interrupt redirects that boundary, retire
// the completed OPR_R value before the handler starts using OPR_R.
wire        gw_in_x  = interrupt_entry && recipe_rni_mem && recipe_state.hardwired &&                 // (gpdst: no branch commits a load)
                       (recipe_state.commit_sel == RECIPE_COMMIT_MEM);                              // (dv_dst, dv_size: the defaults)
wire        gpy_esp  = recipe_state.commit_sel == RECIPE_COMMIT_ESP;
wire        gpy_sig  = recipe_rni_own && (gpy_esp || (recipe_state.commit_sel == RECIPE_COMMIT_SIGSRC));
wire        gpy_vn   = gw_in_x || gpy_sig || (dv_v && !first_lim);                                  // (gprlast, firstlim)
wire        gw_cn    = gw_in_x || (gpy_sig && (gprlast_break_sim != 3'd2)) || gpd_pre[3];                    // a fault cancels it
wire        gw_go    = shift_exec_ns && (pipeline_advance || (gprlast_break_sim == 3'd1));           // (exec, from its two terms)
wire        gw_run  = (gw_go && !(recipe_commit_cancel && gw_cn)) || (gw_in_x && !recipe_commit_cancel);      // for ESP's low half (the lanes: gwlane)
wire  [2:0] gpy_dst  = !gpy_sig ? dv_dst : gpy_esp ? 3'd4 : src_reg_sel_r;
wire  [1:0] gpy_size = !gpy_sig ? dv_size : (gpy_esp || (aluop == ALUJMP_BITS32)) ? 2'd2 : 2'd1;
wire        gy_int   = interrupt_entry && (bswsrc_break_sim != 2'd2);
// P2i Lab (gpdst, timing only, 2026-12-24): WHEN IT IS THIS WORD'S VALUE THAT IS WRITTEN. gy_dv, gy_dv1 and gy_dv0, in front of all eight registers' data, waited
// for the size of the write, five gates behind the word's destination field, and for the commit of SIGMA behind the end of a branch: the longest
// ways from the word into the registers. The ROM says it with the word (wdst_predecode, ucode_rom.sv): the destination is one of the registers, or the
// registers' own ALU's word is a move. Nothing else that this port writes (SIGMA, BSWAP, the borrow's mask, a load at an interrupt) comes with
// such a word (above). Of the size only one byte or more counts. SIGMA is chosen by the commit's kind alone, where the word writes no value of its own.
// Checks "P2I BSWSRC" (the data of every write) and "P2I GPRLAST". +p2i_gpdst_break=N (simulation only, broken versions for them): 1, AL and AH are taken for wider ones;
// 2, a move of a byte into AH to BH too; 3, a word's own value does not hold SIGMA back; 4, the end of a load at an interrupt is not seen.
logic [2:0] gpdst_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_gpdst_break=%d", gpdst_break_sim)) gpdst_break_sim = 3'd0;
// synthesis translate_on
wire        gy_byt   = ((gpd_pre[1] && (gpdst_break_sim != 3'd1)) || (gpd_pre[0] && (op_size == 2'd0) && !(gpd_pre[3] && (gpdst_break_sim == 3'd2)))) &&
                       (gprwr_break_sim != 4'd3);                                       // byte 1 from the value's byte 0
`Z486_KEEP_NODE wire        gy_dv  = gpd_pre[2];
`Z486_KEEP_NODE wire        gy_dv1 = gpd_pre[2] && !gy_byt;
`Z486_KEEP_NODE wire        gy_dv0 = gpd_pre[2] &&  gy_byt;
wire        gy_sg    = (gpy_esp || (recipe_state.commit_sel == RECIPE_COMMIT_SIGSRC)) && (!gpd_pre[2] || (gpdst_break_sim == 3'd3));
wire        gy_inb   = gy_int && (op_size == 2'd0) && (gprwr_break_sim != 4'd3);          // a loaded byte
`Z486_KEEP_NODE wire [31:0] gy_oth = (gy_int && (gpdst_break_sim != 3'd4)) ? opr_r : gy_bsw ? {bsw_src[7:0], bsw_src[15:8], bsw_src[23:16], bsw_src[31:24]} :
                                     gy_sg ? sigma : {32{gy_flg && load_wb_alu_flags[0]}};
`Z486_KEEP_NODE wire [7:0] gy_oth1 = gy_inb ? gy_oth[7:0] : gy_oth[15:8];
// synthesis translate_off
wire [31:0] p2i_gy_dv  = (dest == DEST_USTEP_BSWAP) ? {dest_value[7:0], dest_value[15:8], dest_value[23:16], dest_value[31:24]} :
                         ((dest == DEST_USTEP_ALU) && !gr_mov) ? {32{load_wb_alu_flags[0]}} : dest_value;
wire [31:0] p2i_gy_ref = interrupt_entry ? opr_r : gpy_sig ? sigma : p2i_gy_dv;
// synthesis translate_on

wire [31:0] gw_on = gpr_lanes(gpo_vo, gpo_dst, gpo_size);
wire [31:0] gw_yn = gpr_lanes(gpy_vn, gpy_dst, gpy_size);
wire [31:0] gw_an = gpr_lanes(gpd_pre[3] && recipe_state.hardwired && !sbbs_sel && !gr_mov, dst_reg_sel_r, op_size);                      // (gpralu, gpdst)
// by lane: bits 31:16, 15:8, 7:0
wire [23:0] gl_on = {gw_on[31:24], gw_on[23:16] | gw_on[15:8], gw_on[7:0]};
wire [23:0] gl_yn = {gw_yn[31:24], gw_yn[23:16] | gw_yn[15:8], gw_yn[7:0]};
wire [23:0] gl_an = {gw_an[31:24], gw_an[23:16] | gw_an[15:8], gw_an[7:0]};
wire        gw_ct1 = (gpo_sel == 2'd2) && gw_ct && (gprlast_break_sim != 3'd4);                       // REP STOS's count: ECX or CX
wire [23:0] gl_ct = {6'd0, gw_ct1 && instr.addr32, 1'b0, 6'd0, gw_ct1, 1'b0, 6'd0, gw_ct1, 1'b0};
// P2i Lab (gwlane, timing only, both cores, 2026-12-24): THE STALL AND THE FAULTS IN EACH LANE'S OWN GATE. That the word's write goes was one signal (gw_run with
// 22 readers, gw_run2 with 182), made from them on the way from the middle of the chip and then spread over the lanes' enables and selects: two far hops, one
// behind the other, in front of 256 registers. Each lane takes the two itself now, from copies of its own (z486.sv exc_gw, afi_gw), in one gate of six inputs: the
// older write, the lanes of a word that writes a register by its destination field (gl_n: the stall holds it, no fault), those of a write that a fault cancels (gl_f:
// the registers' ALU, SIGMA's commit, a load's end at an interrupt, which comes while no word runs), the word runs, a fault, that load's end. No word is of both
// kinds (gpdst). Checks "P2I GPRLAST" (enables and data against the former ones, every clock) and "P2I GWLANE" (the copies, the two kinds).
// +p2i_gwlane_break=N (simulation only, broken versions for them): 1, the enables do not see a fault; 2, the data's choice does not see that the word waits.
logic [1:0] gwlane_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_gwlane_break=%d", gwlane_break_sim)) gwlane_break_sim = 2'd0;
// synthesis translate_on
wire        gwl_n    = dv_v && !first_lim && !gpd_pre[3];
wire        gwl_sk   = (gpy_esp || (recipe_state.commit_sel == RECIPE_COMMIT_SIGSRC)) && !gpd_pre[3];                     // SIGMA's commit, by its kind alone
wire        gwl_f    = gw_in_x || (gpy_sig && !gpd_pre[3]) || (gpd_pre[3] && recipe_state.hardwired && (!first_lim || !(sbbs_sel || gr_mov)));
wire  [2:0] gwl_fd   = !gwl_sk ? dst_reg_sel_r : gpy_esp ? 3'd4 : src_reg_sel_r;
wire  [1:0] gwl_fs   = !gwl_sk ? op_size : (gpy_esp || (aluop == ALUJMP_BITS32)) ? 2'd2 : 2'd1;
wire [31:0] gwl_nl   = gpr_lanes(gwl_n, dv_dst, dv_size);
wire [31:0] gwl_fl   = gpr_lanes(gwl_f, gwl_fd, gwl_fs);
`Z486_KEEP_NODE wire [23:0] gl_n  = {gwl_nl[31:24], gwl_nl[23:16] | gwl_nl[15:8], gwl_nl[7:0]};
`Z486_KEEP_NODE wire [23:0] gl_f  = {gwl_fl[31:24], gwl_fl[23:16] | gwl_fl[15:8], gwl_fl[7:0]};
wire [23:0] gl_nc    = gl_n | gl_ct;
wire [23:0] gl_oc    = gl_on | gl_ct;
wire        gwl_g    = gwl_go || (shift_exec_ns && (gprlast_break_sim == 3'd1));                            // (gprlast: broken versions)
wire        gwl_x    = gwl_fx && !(gpy_sig && (gprlast_break_sim == 3'd2));
wire        gwl_gs   = gwl_g || (gprlast_break_sim == 3'd3) || (gwlane_break_sim == 2'd2);
wire        gwl_xe   = gwl_x && (gwlane_break_sim != 2'd1);
logic [23:0] gl_en, gl_so;
always_comb
    for (int k = 0; k < 24; k++) begin
        gl_en[k] = gl_on[k] || (gl_nc[k] && gwl_g) || (gl_f[k] && !gwl_xe && (gwl_g || gw_in_x));
        gl_so[k] = gl_oc[k] && !(gl_n[k] && gwl_gs && (gprwr_break_sim != 4'd1)) &&
                   !(gl_f[k] && !gwl_x && (gwl_gs || gw_in_x) && ((gprwr_break_sim != 4'd1) || gl_an[k]));
    end
// synthesis translate_off
longint p2i_gwl_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ({gwl_go, gwl_fx} !== {exec, recipe_commit_cancel})
        $fatal(1, "P2I GWLANE MISMATCH: the word runs %b, a fault %b, by the registers' copies %b %b", exec, recipe_commit_cancel, gwl_go, gwl_fx);
    if ((exec || gw_in_x) && (((gl_n | gl_f) !== (gl_yn | gl_an)) || ((gl_f != 24'd0) && ((gl_n != 24'd0) || !gw_cn))))
        $fatal(1, "P2I GWLANE MISMATCH: the lanes of the word's destination field %h, of a write that a fault cancels %h, before %h %h (destination %02x, a fault cancels %b)",
               gl_n, gl_f, gl_yn, gl_an, dest, gw_cn);
    if (exec && (gl_n != 24'd0)) p2i_gwl_n[0] <= p2i_gwl_n[0] + 1;
    if (exec && (gl_f != 24'd0) && !recipe_commit_cancel) p2i_gwl_n[1] <= p2i_gwl_n[1] + 1;
    if (exec && (gl_f != 24'd0) && recipe_commit_cancel) p2i_gwl_n[2] <= p2i_gwl_n[2] + 1;
    if (exec && (gl_n != 24'd0) && recipe_commit_cancel) p2i_gwl_n[3] <= p2i_gwl_n[3] + 1;
end
final $display("[data_unit] gwlane coverage: registers written by a destination field %0d, by the others %0d; faults beside the others %0d, beside the first %0d", p2i_gwl_n[0],
               p2i_gwl_n[1], p2i_gwl_n[2], p2i_gwl_n[3]);
// synthesis translate_on
wire [31:0] gd_o  = {gpo_data[31:16], ((gpo_size == 2'd0) && (gprwr_break_sim != 4'd3)) ? gpo_data[7:0] : gpo_data[15:8], gpo_data[7:0]};
wire [31:0] gd_y  = {({16{gy_dv}} & dest_value[31:16]) | gy_oth[31:16],                                             // (bswsrc)
                     ({8{gy_dv1}} & dest_value[15:8]) | ({8{gy_dv0}} & dest_value[7:0]) | gy_oth1,
                     ({8{gy_dv}} & dest_value[7:0]) | gy_oth[7:0]};
// synthesis translate_off
longint p2i_bsw_n = 0;
always @(posedge clk) if (reset_n && gpy_vn && gw_run) begin
    if ({gd_y[31:16], (gpy_size == 2'd0) ? 8'd0 : gd_y[15:8], gd_y[7:0]} !==
        {p2i_gy_ref[31:16], (gpy_size == 2'd0) ? 8'd0 : p2i_gy_ref[15:8], p2i_gy_ref[7:0]})
        $fatal(1, "P2I BSWSRC MISMATCH: %08x, before %08x (destination %02x, size %0d, interrupt %b)", gd_y, p2i_gy_ref, dest, gpy_size, interrupt_entry);
    if (gy_bsw) p2i_bsw_n <= p2i_bsw_n + 1;
    if (gpy_sig)                           p2i_gpd_n[0] <= p2i_gpd_n[0] + 1;                // (gpdst)
    else if (gy_int)                       p2i_gpd_n[1] <= p2i_gpd_n[1] + 1;
    else if (gpd_pre[1])                   p2i_gpd_n[2] <= p2i_gpd_n[2] + 1;
    else if (gpd_pre[3] && gpd_pre[2])     p2i_gpd_n[3] <= p2i_gpd_n[3] + 1;
    else if (gpd_pre[2])                   p2i_gpd_n[4] <= p2i_gpd_n[4] + 1;
end
longint p2i_gpd_n [0:4];
initial for (int k = 0; k < 5; k++) p2i_gpd_n[k] = 0;
final $display("[data_unit] gpdst coverage: registers written with SIGMA %0d, a load at an interrupt %0d, AL or AH by name %0d, a move %0d, a word's value %0d", p2i_gpd_n[0],
               p2i_gpd_n[1], p2i_gpd_n[2], p2i_gpd_n[3], p2i_gpd_n[4]);
always @(posedge clk) if (reset_n) begin
    if (exec && (dest == DEST_USTEP_ALU) && recipe_state.hardwired && (gpd_pre[2] !== (alu_operation == ALU_PASS)))
        $fatal(1, "P2I GPDST MISMATCH: the word beside the registers' ALU is a move %b, its operation %02x", gpd_pre[2], alu_operation);
    if (gw_in_x !== (interrupt_entry && recipe_rni && recipe_state.hardwired && (recipe_state.commit_sel == RECIPE_COMMIT_MEM)))
        $fatal(1, "P2I GPDST MISMATCH: a load ends at an interrupt %b, by the instruction's end %b (word's destination %02x)", gw_in_x, recipe_rni, dest);
end
final $display("[data_unit] bswsrc coverage: BSWAP %0d", p2i_bsw_n);
// synthesis translate_on

`Z486_KEEP_NODE wire gr_im = (af_tree == ALUSRC_IMM);                                                // (gpralu)
// P2i Lab (roomq): where ESP's low half comes from on this edge (z486.sv, the room of a 16-bit stack)
// P2i Lab (roomnf, timing only, both cores, 2026-12-29): THE STACK'S ROOM DOES NOT WAIT FOR THE FAULTS. ss16_room_q (z486.sv) asks a clock early whether the stack has room,
// of the value that ESP takes on this edge. A fault keeps the word's own write out of ESP: so the segment's limit check stood in front of that question (-4.99 ns at 110 MHz).
// But nothing issues in the clock behind a fault: nobody reads what the register says there, and a clock later it knows ESP as it is. The answers are those of a word that no
// fault stops. Checks "P2I ROOMNF" (here, without a fault, against the former terms; in z486.sv: no POP and no RET issues in that clock), "P2I ROOMQ", "P2I XDOWN".
// +p2i_roomnf_break (simulation only, a broken version for them): a waiting word's write counts.
logic       roomnf_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_roomnf_break")) roomnf_break_sim = 1'b1;
// synthesis translate_on
wire        nf_go  = gwl_g || roomnf_break_sim;
wire        nf_run = gw_go || gw_in_x;
logic [2:0] nf_en, nf_so;                                  // the lanes of ESP: bits 31:16, 15:8, 7:0
always_comb
    for (int k = 0; k < 3; k++) begin
        nf_en[k] = gl_on[8*k + 4] || (gl_nc[8*k + 4] && nf_go) || (gl_f[8*k + 4] && (nf_go || gw_in_x));
        nf_so[k] = gl_oc[8*k + 4] && !(gl_n[8*k + 4] && nf_go) && !(gl_f[8*k + 4] && (nf_go || gw_in_x));
    end
// synthesis translate_off
always @(posedge clk) if (reset_n && !recipe_commit_cancel && (({nf_en, nf_so} !== {gl_en[20], gl_en[12], gl_en[4], gl_so[20], gl_so[12], gl_so[4]}) || (nf_run !== gw_run)))
    $fatal(1, "P2I ROOMNF MISMATCH: ESP's lanes written %b, by an older load %b (the word runs %b), before %b %b (%b)", nf_en, nf_so, nf_run, {gl_en[20], gl_en[12], gl_en[4]},
           {gl_so[20], gl_so[12], gl_so[4]}, gw_run);
// synthesis translate_on
assign esp16_keep = !nf_en[0] && !nf_en[1];
// P2i Lab (popsig, the Fast core, 2026-12-29): A POP'S OWN NEW POINTER. The room of the stack is asked a clock early (roomq): of SIGMA where a push's or a call's commit
// writes it into ESP. A POP writes SIGMA too, but by its word's destination field (eSP <- SIGMA), and that counted as a value nobody knows: the answer was "no" for a
// clock. Two POPs in a row went as direct loads, the third found that "no" and took its microcode, which writes ESP in the same way: so did every one behind it, and
// the RET at the end (five clocks more). It is the ordinary end of a function in every program with a 16-bit stack and in Windows 95's 32-bit programs (xdown):
// 1.9 to 3.2 % of all clocks there and in 3DBench. A word that moves SIGMA into ESP counts now like the commit. Checks "P2I ROOMQ", "P2I XDOWN" (the register against
// the pointer, every clock), "P2I GPRLAST" (this term). +p2i_popsig_off (simulation): as before. +p2i_popsig_break=N (simulation only, broken versions for them):
// 1, a waiting word counts too; 2, any word that moves something into ESP does.
logic       popsig_off_sim = 1'b0;
logic [1:0] popsig_break_sim = 2'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_popsig_off")) popsig_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_popsig_break=%d", popsig_break_sim)) popsig_break_sim = 2'd0;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire        esp_mvs = (dest == DEST_eSP) && ((source_field == SRC_SIGMA) || (popsig_break_sim == 2'd2)) && !first_lim && !popsig_off_sim;
`else
wire        esp_mvs = 1'b0;
`endif
assign esp16_sig  = (gpy_sig && gpy_esp && nf_run && !gl_an[4] && !gl_an[12]) ||                     // (gprlast, roomnf)
                    (esp_mvs && (gwl_g || (popsig_break_sim == 2'd1)));                              // (popsig)
assign esp16_ld   = (gpo_sel == 2'd0) && !load_wb_is_alu && nf_so[0] && nf_so[1];
assign esp32_ld   = nf_so[2];                                                                       // (xdown)
// P2i Lab (espold, the Fast core, 2026-12-29): THE POINTER OF A FUNCTION'S END. Behind MOV ESP,EBP and ADD ESP,imm8 the answer about the new pointer's room (roomq, xdown)
// was "no" for a clock: the ALU's result comes too late to be asked. The POP EBP or the RET right behind it took its microcode (2 clocks for 1, 8 for 3). On an
// expand-down 32-bit stack (Windows 95's programs) the question has room to spare, 2 MB from both ends for a limit below 1 MB: it is asked of the register that the
// new pointer comes from, EBP, or ESP itself, which moves by 128 bytes at most. Not when an older instruction writes that register on this very edge.
// Checks "P2I XDOWN" (the register against the pointer, a direct load's limit). +p2i_espold_off (simulation): as before. +p2i_espold_break=N (simulation only,
// broken versions for them): 1, an older write is not looked at; 2, any register's move into ESP asks EBP; 3, any operation on ESP counts.
logic       espold_off_sim = 1'b0;
logic [1:0] espold_break_sim = 2'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_espold_off")) espold_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_espold_break=%d", espold_break_sim)) espold_break_sim = 2'd0;
longint     p2i_eo_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (esp32_ai) p2i_eo_n[0] <= p2i_eo_n[0] + 1;
    if (esp32_bp) p2i_eo_n[1] <= p2i_eo_n[1] + 1;
end
final $display("[data_unit] espold coverage: ESP moved by a byte %0d, taken from EBP %0d", p2i_eo_n[0], p2i_eo_n[1]);
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire        eo_w4   = (gl_on[4] || gl_on[12] || gl_on[20]) && (espold_break_sim != 2'd1);
wire        eo_w5   = (gl_on[5] || gl_on[13] || gl_on[21]) && (espold_break_sim != 2'd1);
assign esp32_ai = gl_an[20] && !eo_w4 && nf_run && !espold_off_sim &&
                  ((gr_im && (instr.opcode == 8'h83) && !instr.has_0f && ((alu_operation == ALU_ADD) || (alu_operation == ALU_SUBT))) || (espold_break_sim == 2'd3));
assign esp32_bp = gpd_pre[3] && gr_mov && recipe_state.hardwired && (dst_reg_sel_r == 3'd4) && (op_size == 2'd2) && (source_live == SRC_SRCREG) &&
                  ((src_reg_sel_r == 3'd5) || (espold_break_sim == 2'd2)) && !first_lim && !eo_w5 && nf_run && !espold_off_sim;
`else
assign esp32_ai = 1'b0;
assign esp32_bp = 1'b0;
`endif
// P2i Lab (espst, a correction, 2026-12-24): the lanes that an OLDER instruction writes into ESP on this edge (a direct load's, an operation on memory's, a
// held shift's: gl_on, whatever the word in EX writes itself), else ESP: the stack pointer with which the instruction in its first word begins (z486.sv: TMPeSP and its
// two copies, from which a fault takes it). +p2i_espst_off (simulation only): ESP alone, as before. +p2i_espst_break=N (simulation only, broken versions for the
// check "P2I ESPST"): 1, as before; 2, the upper half is not seen; 3, only the first clock counts; 4, a return's own write counts too (p2i_xferlim).
// esp_late: a direct load has its first clock before it is known whether the load in front of it hits; when that one misses, its ESP comes long behind that clock,
// and the kept stack pointer is loaded once more then (nothing but direct loads runs beside a load that waits). A direct RETURN writes ESP the same way, but that
// write is its own, and a return whose target lies beyond the limit is undone (xferlim): it goes back to the stack pointer that it began with. No instruction
// issues behind a return before that write (P2I RET1).
logic       espst_off_sim = 1'b0;
logic [2:0] espst_break_sim = 3'd0;
// synthesis translate_off
initial begin
    if ($test$plusargs("p2i_espst_off")) espst_off_sim = 1'b1;
    if (!$value$plusargs("p2i_espst_break=%d", espst_break_sim)) espst_break_sim = 3'd0;
end
// synthesis translate_on
wire        es_on = !espst_off_sim && (espst_break_sim != 3'd1) && (!load_wb_ret || (espst_break_sim == 3'd4));
assign esp_start  = {(gl_on[20] && es_on && (espst_break_sim != 3'd2)) ? gd_o[31:16] : esp[31:16],
                     (gl_on[12] && es_on) ? gd_o[15:8] : esp[15:8], (gl_on[4] && es_on) ? gd_o[7:0] : esp[7:0]};
assign esp_late   = es_on && (espst_break_sim != 3'd3) && (gpo_sel == 2'd0) && (gl_on[20] || gl_on[12] || gl_on[4]);

// (gpralu) the registers' ALU
wire        gr_c   = (alu_operation == ALU_ADC) || (alu_operation == ALU_SBB);
wire        gr_neg = (alu_operation == ALU_NEG);                                                    // 0 - DSTREG: ~DSTREG + 0 + 1
wire        gr_p   = (alu_operation == ALU_ADD) || (alu_operation == ALU_ADC) || (alu_operation == ALU_DEC);        // the second operand; DEC: ones
wire        gr_q   = (alu_operation == ALU_SUBT) || (alu_operation == ALU_SBB) || (alu_operation == ALU_DEC);       //   its complement
wire        gr_ci  = gr_c ? ((eflags_fwd[0] && (gpralu_break_sim != 3'd1)) ^ (alu_operation == ALU_SBB)) :
                            ((alu_operation == ALU_SUBT) || (alu_operation == ALU_INC) || gr_neg);
wire        gr_ar  = gr_p || gr_q || gr_neg || (alu_operation == ALU_INC);
`Z486_KEEP_NODE wire [1:0] gr_k = gr_ar ? 2'd0 : (alu_operation == ALU_AND) ? 2'd1 : (alu_operation == ALU_OR) ? 2'd2 : 2'd3;
`Z486_KEEP_NODE wire gr_on = ((af_tree == ALUSRC_CONST_NEG1) && (gpralu_break_sim != 3'd4)) || ((alu_operation == ALU_NOT) && (gpralu_break_sim != 3'd2));
wire [31:0] gr_b0  = as_src | ({32{gr_im}} & instr.immediate) | {32{gr_on}};
`Z486_KEEP_NODE wire [31:0] gr_b = (gpralu_break_sim == 3'd3) ? gr_b0 :
                                   {alu_lanes[4] ? opr_r[31:16] : gr_b0[31:16], as_opr[15:8] | ({8{as_own[1]}} & gr_b0[15:8]),
                                    as_opr[7:0] | ({8{as_own[0]}} & gr_b0[7:0])};
wire [31:0] gr_sum = (sh_dst ^ {32{gr_neg}}) + ((gr_b & {32{gr_p}}) | (~gr_b & {32{gr_q}})) + {31'd0, gr_ci};
`Z486_KEEP_NODE wire [31:0] gr_res = (gr_k == 2'd0) ? gr_sum : (gr_k == 2'd1) ? (sh_dst & gr_b) : (gr_k == 2'd2) ? (sh_dst | gr_b) : (sh_dst ^ gr_b);
// synthesis translate_off
int p2i_gr_n [0:4];
initial for (int k = 0; k < 5; k++) p2i_gr_n[k] = 0;
always @(posedge clk) if (reset_n && gw_run && (dest == DEST_USTEP_ALU) && recipe_state.hardwired && !sbbs_sel) begin
    if ((alu_operation == ALU_PASS) ? ((source_live != SRC_SRCREG) && (source_live != SRC_IMM)) :
        (((gr_res ^ alu_result) & {{16{op_size[1]}}, {8{op_size != 2'd0}}, 8'hFF}) !== 32'd0) || (source_live != SRC_DSTREG))
        $fatal(1, "P2I GPRALU MISMATCH: %08x, the full ALU's result %08x (operation %02x, sources %02x %02x, operands %08x %08x, size %0d)", gr_res, alu_result,
               alu_operation, source_live, alu_source_live, sh_dst, gr_b, op_size);
    if (alu_operation == ALU_PASS) p2i_gr_n[4] <= p2i_gr_n[4] + 1;
    else begin
        p2i_gr_n[{1'b0, gr_k}] <= p2i_gr_n[{1'b0, gr_k}] + 1;
    end
end
final $display("[data_unit] gpralu coverage: sums %0d, AND %0d, OR %0d, XOR and NOT %0d, moves %0d", p2i_gr_n[0], p2i_gr_n[1], p2i_gr_n[2], p2i_gr_n[3], p2i_gr_n[4]);
// synthesis translate_on

// the ALU's result enters by the last select; so does the older write's data (gprlast: which is chosen behind the stall)
`Z486_KEEP_NODE wire [7:0] gr_r1 = ((op_size == 2'd0) && (gprwr_break_sim != 4'd2)) ? gr_res[7:0] : gr_res[15:8];      // P2i Lab (gpdst)
logic [7:0][31:0] gpr_next;
always_comb begin
    for (int r = 0; r < 8; r++) begin
        gpr_next[r][7:0]   = gl_so[r]      ? gd_o[7:0]   : gw_an[r]      ? gr_res[7:0]   : gd_y[7:0];      // (gpralu: gr_res)
        gpr_next[r][15:8]  = gl_so[8 + r]  ? gd_o[15:8]  : gl_an[8 + r]  ? gr_r1         : gd_y[15:8];
        gpr_next[r][31:16] = gl_so[16 + r] ? gd_o[31:16] : gw_an[24 + r] ? gr_res[31:16] : gd_y[31:16];
    end
end
// synthesis translate_off
// P2I GPRLAST: the former enables (gl_o and gl_y are read by z486.sv's roomq statistic, too), the former choice of the data and ESP's terms
wire        gw_in_v = gw_in_x && !recipe_commit_cancel;
wire        p2i_gl_sig = recipe_rni && (gpy_esp || (recipe_state.commit_sel == RECIPE_COMMIT_SIGSRC));
wire        p2i_gl_dv  = dv_v && !((dest == DEST_USTEP_ALU) && recipe_commit_cancel);
wire        gpy_v   = gw_in_v || (p2i_gl_sig ? (exec && !recipe_commit_cancel) : (exec && p2i_gl_dv && !first_lim));
wire        gpo_v   = (gpo_sel == 2'd2) ? (exec && gw_ct) : gpo_vo;
wire [31:0] gw_o    = gpr_lanes(gpo_v, gpo_dst, gpo_size);
wire [31:0] gw_y    = gpr_lanes(gpy_v, p2i_gl_sig ? (gpy_esp ? 3'd4 : src_reg_sel_r) : dv_dst,
                                p2i_gl_sig ? ((gpy_esp || (aluop == ALUJMP_BITS32)) ? 2'd2 : 2'd1) : dv_size);
wire [31:0] gw_al   = gpr_lanes(exec && (dest == DEST_USTEP_ALU) && recipe_state.hardwired && !recipe_commit_cancel && !sbbs_sel, dst_reg_sel_r, op_size);
wire [23:0] gl_o    = {gw_o[31:24], gw_o[23:16] | gw_o[15:8], gw_o[7:0]};
wire [23:0] gl_y    = {gw_y[31:24], gw_y[23:16] | gw_y[15:8], gw_y[7:0]};
wire [23:0] gl_al   = {gw_al[31:24], gw_al[23:16] | gw_al[15:8], gw_al[7:0]};
`ifdef P2I_CORE_FAST
wire        p2i_mvs = !p2i_gl_sig && dv_v && (dv_dst == 3'd4) && (dest == DEST_eSP) && (source_live == SRC_SIGMA) && !popsig_off_sim;       // (popsig)
`else
wire        p2i_mvs = 1'b0;
`endif
longint     p2i_mvs_n = 0;
always @(posedge clk) if (reset_n && esp_mvs && esp16_sig) p2i_mvs_n <= p2i_mvs_n + 1;
final $display("[data_unit] popsig coverage: words that move SIGMA into ESP %0d", p2i_mvs_n);
int         p2i_gl_n [0:4];
initial for (int k = 0; k < 5; k++) p2i_gl_n[k] = 0;
always @(posedge clk) if (reset_n) begin
    if (gl_en !== (gl_o | gl_y | gl_al))
        $fatal(1, "P2I GPRLAST MISMATCH: the registers' enables %h, before %h (destination %02x, runs %b, fault %b, SIGMA %b, interrupt %b)", gl_en,
               gl_o | gl_y | gl_al, dest, exec, recipe_commit_cancel, gpy_sig, gw_in_x);
    if ((gl_so & gl_en) !== (gl_o & ~gl_y & ~gl_al))
        $fatal(1, "P2I GPRLAST MISMATCH: the older write's lanes %h, before %h (destination %02x, runs %b)", gl_so & gl_en, gl_o & ~gl_y & ~gl_al, dest, exec);
    if (!recipe_commit_cancel && {esp16_sig, esp16_ld} !== {((p2i_gl_sig && gpy_esp) || p2i_mvs) && gl_y[4] && gl_y[12] && !gl_al[4] && !gl_al[12],
                                   (gpo_sel == 2'd0) && !load_wb_is_alu && gl_o[4] && gl_o[12] && !gl_y[4] && !gl_y[12] && !gl_al[4] && !gl_al[12]})
        $fatal(1, "P2I GPRLAST MISMATCH: ESP's low half from SIGMA %b, from a load %b", esp16_sig, esp16_ld);
    if (shift_exec_ns && !exec && |(gl_yn | gl_an)) p2i_gl_n[0] <= p2i_gl_n[0] + 1;
    if (shift_exec_ns && !exec && |(gl_o & (gl_yn | gl_an))) p2i_gl_n[1] <= p2i_gl_n[1] + 1;
    if (exec && recipe_commit_cancel && |(gl_yn | gl_an)) p2i_gl_n[2] <= p2i_gl_n[2] + 1;
    if (exec && |(gl_o & (gl_yn | gl_an))) p2i_gl_n[3] <= p2i_gl_n[3] + 1;
    if (gw_in_v) p2i_gl_n[4] <= p2i_gl_n[4] + 1;
end
final $display("[data_unit] gprlast coverage: a word that writes a register waits %0d, an older write to it meanwhile %0d, faults in its clock %0d, both write %0d, at an interrupt %0d",
               p2i_gl_n[0], p2i_gl_n[1], p2i_gl_n[2], p2i_gl_n[3], p2i_gl_n[4]);
// synthesis translate_on
// P2i Lab (p5): what EDX holds behind a reset: family 5, model 2, stepping 5 (a Pentium of 75 to 100 MHz); the 486 core keeps its own
`ifdef P2I_CORE_FAST
wire [31:0] rst_edx = p5_off_sim ? 32'h0000_0303 : 32'h0000_0525;
`else
wire [31:0] rst_edx = 32'h0000_0303;
`endif
always_ff @(posedge clk) begin
    if (!reset_n) begin
        eax     <= 32'd0;
        ecx     <= 32'd0;
        edx     <= rst_edx;
        ebx     <= 32'd0;
        esp     <= 32'd0;
        ebp     <= 32'd0;
        esi     <= 32'd0;
        edi     <= 32'd0;
    end else begin
        if (gl_en[0]) eax[7:0] <= gpr_next[0][7:0];
        if (gl_en[1]) ecx[7:0] <= gpr_next[1][7:0];
        if (gl_en[2]) edx[7:0] <= gpr_next[2][7:0];
        if (gl_en[3]) ebx[7:0] <= gpr_next[3][7:0];
        if (gl_en[4]) esp[7:0] <= gpr_next[4][7:0];
        if (gl_en[5]) ebp[7:0] <= gpr_next[5][7:0];
        if (gl_en[6]) esi[7:0] <= gpr_next[6][7:0];
        if (gl_en[7]) edi[7:0] <= gpr_next[7][7:0];
        if (gl_en[8]) eax[15:8] <= gpr_next[0][15:8];
        if (gl_en[9]) ecx[15:8] <= gpr_next[1][15:8];
        if (gl_en[10]) edx[15:8] <= gpr_next[2][15:8];
        if (gl_en[11]) ebx[15:8] <= gpr_next[3][15:8];
        if (gl_en[12]) esp[15:8] <= gpr_next[4][15:8];
        if (gl_en[13]) ebp[15:8] <= gpr_next[5][15:8];
        if (gl_en[14]) esi[15:8] <= gpr_next[6][15:8];
        if (gl_en[15]) edi[15:8] <= gpr_next[7][15:8];
        if (gl_en[16]) eax[31:16] <= gpr_next[0][31:16];
        if (gl_en[17]) ecx[31:16] <= gpr_next[1][31:16];
        if (gl_en[18]) edx[31:16] <= gpr_next[2][31:16];
        if (gl_en[19]) ebx[31:16] <= gpr_next[3][31:16];
        if (gl_en[20]) esp[31:16] <= gpr_next[4][31:16];
        if (gl_en[21]) ebp[31:16] <= gpr_next[5][31:16];
        if (gl_en[22]) esi[31:16] <= gpr_next[6][31:16];
        if (gl_en[23]) edi[31:16] <= gpr_next[7][31:16];
    end
end

// synthesis translate_off
// P2I GPRWR: the former always block on a copy of the registers: what it would have written on this edge is compared with
// what the registers hold behind it.
logic [7:0][31:0] p2i_gw, p2i_gw_r;
logic             p2i_gw_on = 1'b0;
longint           p2i_gw_n2 = 0;
wire  [31:0]      p2i_gw_alu = sbbs_sel ? {32{load_wb_alu_flags[0]}} : alu_result;
task automatic p2i_gw_put(input logic [2:0] reg_sel, input logic [31:0] value, input logic [1:0] size);
    if (size == 2'd0) begin
        if (reg_sel[2]) p2i_gw[{1'b0, reg_sel[1:0]}][15:8] = value[7:0];
        else            p2i_gw[{1'b0, reg_sel[1:0]}][7:0]  = value[7:0];
    end else if (size == 2'd1) p2i_gw[reg_sel][15:0] = value[15:0];
    else if (size == 2'd2)     p2i_gw[reg_sel] = value;
endtask
always @(posedge clk) begin
    p2i_gw_on <= reset_n;
    p2i_gw = {edi, esi, ebp, esp, ebx, edx, ecx, eax};
    if (reset_n) begin
        if (p2i_gw_on && (p2i_gw !== p2i_gw_r))
            $fatal(1, "P2I GPRWR MISMATCH: edi esi ebp esp ebx edx ecx eax %h, the former block %h", p2i_gw, p2i_gw_r);
        if ($countones({|gw_o, |gw_y, |gw_al}) > 1) p2i_gw_n2 <= p2i_gw_n2 + 1;
        if (recipe_shift_write.valid && recipe_memory_write.valid) begin
            $fatal(1, "P2I GPRWR MISMATCH: two commits of one word");
        end
            if (recipe_shift_write.valid)
                p2i_gw_put(recipe_shift_write.dst, recipe_shift_data,
                          recipe_shift_write.size);

            // P2i Lab (cmpd): a direct CMP / TEST writes its flags only
            if (load_wb_valid && !older_cancel && !load_wb_noreg)                                  // (oldc)
                p2i_gw_put(load_wb_dst, load_wb_commit_data, load_wb_size);

            // A chained successor may own EX while an older hardwired load's
            // pending token retires. The token is already fully qualified.
            if (recipe_memory_write.valid && !older_cancel)                                        // (oldc)
                p2i_gw_put(recipe_memory_write.dst, opr_r,
                          recipe_memory_write.size);

            // A younger VIPT candidate can shadow the ROM writeback slot of a
            // hardwired load.  If an interrupt redirects that boundary, retire
            // the completed OPR_R value before the handler starts using OPR_R.
            if (interrupt_entry && recipe_rni && recipe_state.hardwired &&
                (recipe_state.commit_sel == RECIPE_COMMIT_MEM) &&
                !recipe_commit_cancel)
                p2i_gw_put(dst_reg_sel_r, opr_r, op_size);

            if (exec) begin
                case (first_lim ? 7'h7F : dest)                                                   // (firstlim)
                    DEST_EAX: p2i_gw[0] = dest_value;
                    DEST_EDX: p2i_gw[2] = dest_value;
`ifdef P2I_CORE_FAST
                    DEST_ECX: p2i_gw[1] = dest_value;
                    DEST_EBX: p2i_gw[3] = dest_value;
`endif
                    DEST_ESP: p2i_gw[4] = dest_value;
                    DEST_eSP:
                        if ((pe || !rmss_off_sim) && stack32)
                            p2i_gw[4] = dest_value;
                        else
                            p2i_gw[4][15:0] = dest_value[15:0];
                    DEST_EBP: p2i_gw[5] = dest_value;

                    DEST_DSTREG: p2i_gw_put(dst_reg_sel_r, dest_value, op_size);
                    DEST_SRCREG: p2i_gw_put(src_reg_sel_r, dest_value, op_size);
                    DEST_AX:     p2i_gw_put(3'd0, dest_value, 2'd1);
                    DEST_BP:     p2i_gw_put(3'd5, dest_value, 2'd1);
                    DEST_eAX_AL: p2i_gw_put(3'd0, dest_value, op_size);
                    DEST_eDX_AH: p2i_gw_put(op_size == 2'd0 ? 3'd4 : 3'd2,
                                           dest_value, op_size);
                    DEST_eCX: p2i_gw_put(3'd1, dest_value, instr.addr32 ? 2'd2 : 2'd1);
                    DEST_eSI: p2i_gw_put(3'd6, dest_value, instr.addr32 ? 2'd2 : 2'd1);
                    DEST_eDI: p2i_gw_put(3'd7, dest_value, instr.addr32 ? 2'd2 : 2'd1);
                    DEST_AL:  p2i_gw_put(3'd0, dest_value, 2'd0);
                    DEST_AH:  p2i_gw_put(3'd4, dest_value, 2'd0);

                    DEST_USTEP_BSWAP:
                        p2i_gw_put(src_reg_sel_r,
                                  {dest_value[7:0], dest_value[15:8],
                                   dest_value[23:16], dest_value[31:24]}, 2'd2);

                    DEST_USTEP_ALU:
                        if (recipe_state.hardwired &&
                            !recipe_commit_cancel)
                            p2i_gw_put(dst_reg_sel_r, p2i_gw_alu, op_size);     // P2i Lab (sbbs)

                    // POPA/POPAD discard the popped ESP slot (their eSP words set
                    // the pointer); a task switch's IRF loads do write ESP. Index
                    // 0x70-0x77 is DR0-3/TR6-7 (MOV DRn), not a GPR.
                    DEST_IRF:
                        if (countr[5:3] != 3'b100 && countr[6:3] != 4'b1110 &&
                            !(countr[2:0] == 3'd4 && !instr.has_0f && instr.opcode == 8'h61 && ((source_field == SRC_OPR_R) || popatss_off_sim)))
                            p2i_gw_put(countr[2:0], dest_value,
                                      is_dword ? 2'd2 : 2'd1);
                    default: ;
                endcase

                // REP STOS records its restartable count only after the element
                // store has cleared DLY. The loop can then bypass its redundant
                // COUNTR->eCX word without exposing a decremented count on a
                // faulting store.
                // P2i Lab: REPNE STOS too (rep_lock 1x: F2 or F3), which runs as REP STOS: with
                // F3 only, a REPNE STOS whose later element faulted kept the count it started with.
                if (!instr.has_0f &&
                    ((instr.opcode == 8'hAA) || (instr.opcode == 8'hAB)) &&
                    instr.rep_lock[1] &&
                    (dest == DEST_eDI) && (source_field == SRC_SIGMA))
                    p2i_gw_put(3'd1, countr, instr.addr32 ? 2'd2 : 2'd1);

                if (recipe_rni && !recipe_commit_cancel &&
                    recipe_state.commit_sel == RECIPE_COMMIT_SIGSRC)
                    p2i_gw_put(src_reg_sel_r, sigma,
                              aluop == ALUJMP_BITS32 ? 2'd2 : 2'd1);

                if (recipe_rni && !recipe_commit_cancel &&
                    recipe_state.commit_sel == RECIPE_COMMIT_ESP)
                    p2i_gw[4] = sigma;

            end

    end
    p2i_gw_r <= p2i_gw;
end
final $display("[data_unit] gprwr coverage: clocks with two or more register writes %0d", p2i_gw_n2);
// synthesis translate_on

//=============================================================================
// Arithmetic state and flags
//=============================================================================

// Arithmetic state is retired beside its producer so result selection does
// not cross the top-level module boundary.
wire flag2_class_uc = (aluop == ALUJMP_ALU)    || (aluop == ALUJMP_INCDEC) ||
                      (aluop == ALUJMP_CMPTST) || (aluop == ALUJMP_AND)    ||
                      (aluop == ALUJMP_OR)     || (aluop == ALUJMP_XOR)    ||
                      (aluop == ALUJMP_ADD)    || (aluop == ALUJMP_ADC)    ||
                      (aluop == ALUJMP_SUB)    || (aluop == ALUJMP_CMP)    ||
                      (aluop == ALUJMP_AAAAAS) || (aluop == ALUJMP_DAADAS);

wire flag2_zf = flag2_size_r == 2'd0 ? flag2_result_r[7:0] == 8'd0 :
                flag2_size_r == 2'd1 ? flag2_result_r[15:0] == 16'd0 :
                                            flag2_result_r == 32'd0;
wire flag2_sf = flag2_size_r == 2'd0 ? flag2_result_r[7] :
                flag2_size_r == 2'd1 ? flag2_result_r[15] :
                                            flag2_result_r[31];
wire flag2_pf = ~^flag2_result_r[7:0];

// P2i Lab: SIGMA's next state as one final 4:1 select (timing study 5, fwd5-sigma, with its
// review's fix). The old always_ff was a priority chain (stack issue > call gate > exec
// {SHIFT1 setup | barrel | 17 ALU aluops | 8 mul/div aluops if muldiv_sigma_write}, then the
// descriptor tail ldf_sigma, then any_fault, else hold) that Quartus built as up to four LUTs
// after the late setup / barrel / ALU results. Now reset and any_fault stay on the synchronous
// clear and the hold on a clock enable (sg_we: exactly the cycles in which the old chain
// assigned SIGMA), and two kept select bits (11 ALU, 10 barrel, 01 SHIFT1 setup, 00 sg_other)
// pick the value in one LUT per bit. The exec port and the mul/div guard act only through
// sg_we: when sg_we is set and none of ldf_sigma / stack / gate is, exec is 1 and the word is
// one of the exec classes, so they are not needed in the selects or in sg_other (uc_exec still
// enters the selects and sg_other through ldf_sigma and gate_detect, which carry it).
// Checked in simulation below ("P2I SIGMA5 MISMATCH").
wire sg_alu17 = (aluop == ALUJMP_ALU)    || (aluop == ALUJMP_INCDEC) ||
                (aluop == ALUJMP_IMCS)   || (aluop == ALUJMP_SZ_EXT) ||
                (aluop == ALUJMP_AND)    || (aluop == ALUJMP_OR)     ||
                (aluop == ALUJMP_XOR)    || (aluop == ALUJMP_SIGN)   ||
                (aluop == ALUJMP_ADD)    || (aluop == ALUJMP_ADC)    ||
                (aluop == ALUJMP_SUB)    || (aluop == ALUJMP_CMP)    ||
                (aluop == ALUJMP_PASS)   || (aluop == ALUJMP_PASS2)  ||
                (aluop == ALUJMP_AAAAAS) || (aluop == ALUJMP_DAADAS) ||
                (aluop == ALUJMP_SERECO);
wire sg_md8   = (aluop == ALUJMP_IMUL3)  || (aluop == ALUJMP_IMUL4)  ||
                (aluop == ALUJMP_SZ_EX2) || (aluop == ALUJMP_DIV5)   ||
                (aluop == ALUJMP_PREDIV) || (aluop == ALUJMP_IDIV1)  ||
                (aluop == ALUJMP_IDIV2)  || (aluop == ALUJMP_DIV7);
wire sg_sel_case = (shift_sigma_sel != 2'd1) && (shift_sigma_sel != 2'd2);
`ifdef P2I_CORE_FAST
// P2i Lab (fmul, the Fast core, 2026-12-05): the fast IMUL / MUL routines put their products in
// SIGMA: FMUL_GO the low one, F6 / F7's flag word (USTEP_IMUL_FLAGS with destination eAX_AL,
// B22 / B28 only: ucode_optimize.py check_fmul_words) the high one. Their delay-slot words copy
// SIGMA to the register, which z486.sv forwards to the successor's address stage
// (dly_fwd_mux). The value enters at the end of sg_other, in the place the old chain gives
// muldiv_sigma_value (none of ldf_sigma / stack / gate / the overflowing barrel): one 2:1 select
// after the DSP sums instead of mul_div's aluop case.
wire sg_fmul = (aluop == ALUJMP_FMUL_GO) ||
               ((aluop == ALUJMP_USTEP_IMUL_FLAGS) && (dest == DEST_eAX_AL));
wire sg_fmul_sel = sg_fmul && !ldf_sigma_ns && !gate_detect_ns && (shift_sigma_sel != 2'd2);        // (stksel: without sg_stack)
`else
wire sg_fmul = 1'b0;
`endif
// P2i Lab (shplain, 2026-12-23): the barrel's output is the shift's result for every count (shifter.sv): SIGMA takes it as it is. The
// former selection of an overflowing shift's fill (sgovf) is gone from here.
wire sg_stack = instr_start && stack_op;
// P2i Lab (sigsel, timing only, 2026-12-17): WHICH value SIGMA takes waited for whether the next instruction issues and whether the
// word in EX runs, the two latest answers of the clock (the stall, the flags' branch). The value is chosen as if nothing stalled
// and no branch jumped (sgx_stack, gate_detect_ns, ldf_sigma_ns); whether SIGMA is written (sg_we) still asks the real ones. In a
// stall nothing is written, and a fault clears SIGMA behind it. One case is left: a branch whose own word writes SIGMA (LOOP's
// count) and that jumps beside a stack instruction decoded behind it: SIGMA takes that instruction's stack pointer. Nobody reads
// SIGMA then: the LOOP's slot word is empty, and an instruction that reads SIGMA has written it. Checks "P2I SIGSEL" (simulation):
// no other case, and P2I SIGMA5 outside it. +p2i_sigsel_junk (simulation only): nonsense in that case, which must change nothing.
// +p2i_sigsel_break=1 (simulation only, a broken version for P2I SIGMA5): an issuing stack instruction is not seen.
logic sigsel_junk_sim = 1'b0, sigsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sigsel_junk")) sigsel_junk_sim = 1'b1;
initial if ($test$plusargs("p2i_sigsel_break=1")) sigsel_break_sim = 1'b1;
// synthesis translate_on
wire sgx_stack = instr_start_ns && stack_op && !sigsel_break_sim;
wire sg_k1 = (shift_sigma_sel == 2'd2) || (sg_sel_case && sg_alu17);  // ALU or barrel
wire sg_k0 = (shift_sigma_sel == 2'd1) || (sg_sel_case && sg_alu17);  // ALU or SHIFT1 setup
`Z486_KEEP_NODE wire sg_s1 = !sgx_stack && !gate_detect_ns && !ldf_sigma_ns && sg_k1;
`Z486_KEEP_NODE wire sg_s0 = !sgx_stack && !gate_detect_ns && !ldf_sigma_ns && sg_k0;
wire [31:0] sg_stack_delta = stack_data32 ? 32'd4 : 32'd2;
// P2i Lab (sgesp, timing only, both cores, 2026-12-24): THE STACK POINTER THAT SIGMA TAKES when a stack instruction issues. Its last choice (SIGMA, a value
// about to be written, ESP) stands among its many readers, the address units, half the chip away from SIGMA, from ESP and from the delay slot's value: there and
// back were two far hops. SIGMA has that gate once more, here, from the same signals. Check "P2I SGESP", every clock. +p2i_sgesp_break (simulation
// only, a broken version for it): a value about to be written is not seen.
logic sgesp_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sgesp_break")) sgesp_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] sg_fesp = esp_k[1] ? sigma : (esp_k[0] && !sgesp_break_sim) ? esp_new : esp;
// synthesis translate_off
longint p2i_sgf_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (sg_fesp !== forwarded_esp)
        $fatal(1, "P2I SGESP MISMATCH: SIGMA's stack pointer %08x, everybody's %08x (kinds %b)", sg_fesp, forwarded_esp, esp_k);
    if (instr_start && stack_op) p2i_sgf_n[esp_k[1] ? 0 : esp_k[0] ? 1 : 2] <= p2i_sgf_n[esp_k[1] ? 0 : esp_k[0] ? 1 : 2] + 1;
end
final $display("[data_unit] sgesp coverage: stack instructions issued behind SIGMA %0d, a value about to be written %0d, ESP itself %0d", p2i_sgf_n[0],
               p2i_sgf_n[1], p2i_sgf_n[2]);
// synthesis translate_on
wire [15:0] sg_new_sp = stack_dir ? sg_fesp[15:0] + sg_stack_delta[15:0]
                                  : sg_fesp[15:0] - sg_stack_delta[15:0];
wire [31:0] sg_stack_value = stack32 ? (stack_dir ? sg_fesp + sg_stack_delta
                                                  : sg_fesp - sg_stack_delta)
                                     : {sg_fesp[31:16], sg_new_sp};
// P2i Lab: the other writers, in the old priority (ldf_sigma came after the chain). ldf_sigma
// is the last word of a descriptor load's skipped tail (5D9: PASS2 of TMPD); LES and its kin
// take their offset register from it. The mul/div value is used only when sg_we is set by
// an executed mul/div word that writes SIGMA (no other case reaches it with both selects 0).
// P2i Lab (stksel, timing only, 2026-12-17): whether the next instruction issues is the latest signal here (sg_stack): it chose the
// stack pointer in front of the choices among the other writers. It chooses last now, on sg_oth. Check "P2I STKSEL"
// (simulation); +p2i_stksel_break (simulation only, a broken version for it): an issuing stack instruction has no priority.
logic stksel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_stksel_break")) stksel_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire sg_stk = sgx_stack && !ldf_sigma_ns && !stksel_break_sim;
wire [31:0] sg_other_md = ldf_sigma_ns   ? tmpd :
                          gate_detect_ns ? {16'd0, tmpc[31:16]} :
                                        muldiv_sigma_value;
`Z486_KEEP_NODE wire sg_a17 = sg_sel_case && sg_alu17;                              // (sigsum, below)
`Z486_KEEP_NODE wire sg_ko  = !sg_a17 && (shift_sigma_sel != 2'd1) && (shift_sigma_sel != 2'd2);
`Z486_KEEP_NODE wire sg_koth = gate_detect_ns || ldf_sigma_ns || sg_ko;                          // (stksel)
`ifdef P2I_CORE_FAST                                      // (sigsum: 0 unless one of these is SIGMA's)
`Z486_KEEP_NODE wire [31:0] sg_orest = {32{sg_koth}} & (sg_fmul_sel ? fmul_sigma_value : sg_other_md);
`else
`Z486_KEEP_NODE wire [31:0] sg_orest = {32{sg_koth}} & sg_other_md;
`endif
// P2i Lab (shdir, timing only, 2026-12-22): two words of the microcode shift OPR_R, 5D0 and A8E: they join the halves of a descriptor's
// base, TMPB's low word above OPR_R's high one (a count of 16, set in the word before). OPR_R stands beside the memory path, and from it
// through the barrel to SIGMA was the core's most frequent slow path. SIGMA takes the two halves here; the barrel's own gate (sg_kbar)
// stays shut for such a word. Check "P2I SHDIR" (simulation) against the shift as it was, and P2I SIGMA5.
// +p2i_shdir_break=N (simulation only, broken versions for them): 1, OPR_R's low word; 2, the word is not seen.
logic [1:0] shdir_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_shdir_break=%d", shdir_break_sim)) shdir_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire sg_dsh = shift_pre[1] && (shift_sigma_sel == 2'd2) && !gate_detect_ns && !ldf_sigma_ns && (shdir_break_sim != 2'd2);
wire [31:0] sg_dshv = {tmpb[15:0], (shdir_break_sim == 2'd1) ? opr_r[15:0] : opr_r[31:16]};
`Z486_KEEP_NODE wire [31:0] sg_oth = sg_stk ? sg_stack_value : (sg_orest | ({32{sg_dsh}} & sg_dshv));                          // (stksel; shdir)
// synthesis translate_off
integer p2i_shdir_n = 0;
always @(posedge clk)
    if (reset_n && exec && shift_pre[1] && (shift_sigma_sel == 2'd2)) begin
        p2i_shdir_n <= p2i_shdir_n + 1;
        if (shifter_inst.p2i_shdir_bad || (sg_dshv !== shifter_inst.p2i_shdir_ref))
            $fatal(1, "P2I SHDIR MISMATCH: %08x, by the shifter %08x (another kind of shift: %b)", sg_dshv, shifter_inst.p2i_shdir_ref,
                   shifter_inst.p2i_shdir_bad);
    end
final $display("[data_unit] shdir coverage: words that join a descriptor's base %0d", p2i_shdir_n);
wire [31:0] p2i_shres = (shift_pre[1] && (shift_sigma_sel == 2'd2)) ? sg_dshv : shift_result;     // the shift's result for the checks below
wire [31:0] p2i_oth_old = ({32{sg_dsh && !sgx_stack}} & sg_dshv) | {32{sgx_stack || gate_detect_ns || ldf_sigma_ns || sg_ko}} &            // (sigsel: on its selects)
`ifdef P2I_CORE_FAST
    ((sg_fmul && !ldf_sigma_ns && !sgx_stack && !gate_detect_ns && (shift_sigma_sel != 2'd2)) ? fmul_sigma_value :
`else
    (
`endif
     ldf_sigma_ns ? tmpd : sgx_stack ? sg_stack_value : gate_detect_ns ? {16'd0, tmpc[31:16]} : muldiv_sigma_value);
always @(posedge clk)
    if (reset_n && (^{sgx_stack, gate_detect_ns, ldf_sigma_ns, sg_ko, shift_sigma_sel} !== 1'bx) && (sg_oth !== p2i_oth_old))
        $fatal(1, "P2I STKSEL MISMATCH: %08x, before %08x (stack %b gate %b ldf %b shift %0d)", sg_oth, p2i_oth_old, sg_stack, gate_detect,
               ldf_sigma, shift_sigma_sel);
// synthesis translate_on
// P2i Lab (sigsum, timing only, 2026-12-17): the adder's sum, the latest value of a word of arithmetic, stood behind the ALU's
// result select and this one. Here SIGMA's last LUT takes the sum, the raw barrel, the rest of the ALU's result with the SHIFT1
// setup (sg_rest) and the other writers (sg_oth), each gated by its own select: an OR of the four. The selects are the former
// ones (sg_s1 / sg_s0 and the ALU's). flag2_result_r below takes the sum the same way. Check "P2I SIGSUM" (simulation) and
// P2I SIGMA5. +p2i_sigsum_break=N (simulation only, broken versions for them): 1, the sum's bits 7:4 also in an ASCII adjust;
// 2, no sign fill; 3, the flag register without the sum's upper half.
logic [1:0] sigsum_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sigsum_break=%d", sigsum_break_sim)) sigsum_break_sim = 2'd0;
// synthesis translate_on
wire [31:0] alu_p_sum, alu_p_other;                      // the ALU's result in parts, {31:16, 15:8, 7:4, 3:0}
wire        alu_p_fill;
wire [1:0]  alu_k_fill;                                  // P2i Lab (sgrest)
wire [3:0]  alu_s_sum, alu_s_other, alu_s_fill;
wire [3:0]  sg_sbrk = (sigsum_break_sim == 2'd1) ? {2'b00, alu_s_sum[0], 1'b0} : 4'd0;
`Z486_KEEP_NODE wire sg_kown = !sgx_stack && !gate_detect_ns && !ldf_sigma_ns;                     // (sigsel)
`Z486_KEEP_NODE wire [3:0] sg_ksum = {4{sg_kown && sg_a17}} & (alu_s_sum | sg_sbrk);
`Z486_KEEP_NODE wire [3:0] sg_kalo = {4{sg_kown && sg_a17}} & alu_s_other;
`Z486_KEEP_NODE wire [3:0] sg_kalf = {4{sg_kown && sg_a17 && (sigsum_break_sim != 2'd2)}} & alu_s_fill;
`Z486_KEEP_NODE wire sg_kbar = sg_kown && (shift_sigma_sel == 2'd2) && !shift_pre[1];                 // (shdir; shplain)
`Z486_KEEP_NODE wire sg_kset = sg_kown && (shift_sigma_sel == 2'd1);
wire [31:0] sg_msum = {{16{sg_ksum[3]}}, {8{sg_ksum[2]}}, {4{sg_ksum[1]}}, {4{sg_ksum[0]}}};
wire [31:0] sg_malo = {{16{sg_kalo[3]}}, {8{sg_kalo[2]}}, {4{sg_kalo[1]}}, {4{sg_kalo[0]}}};
wire [31:0] sg_malf = {{16{sg_kalf[3]}}, {8{sg_kalf[2]}}, {4{sg_kalf[1]}}, {4{sg_kalf[0]}}};
// P2i Lab (sgrest, timing only, 2026-12-24): THE SIGN FILL of SIGMA (MOVSX, MOVZX's kin, CBW, CWD, IMUL's and SAR's setups). One node of 36 readers, behind
// the choice among all sources of the word, stood in the middle of the longest ways to SIGMA. The words that extend a sign read SRCREG, DSTREG, eAX_AL,
// OPR_R, SIGMA or CR0 alone (134 14D 149 15C 156 164 1E6 1E8 1ED 1F0 1F5 77A): the operand's three sign bits have a choice of their own (sg_sn),
// and each group of SIGMA's bits its own fill, gated in the same gate (sg_fl). SAR's setup, a sign too, comes beside the other shifts' (setup_fill,
// shifter.sv). Checks "P2I SGREST" (the fill) and "P2I SIGSUM" (SIGMA's value). +p2i_sgrest_break=N (simulation only, broken versions for them): 1, no
// sign from OPR_R; 2, SAR's setup without its sign; 3, a word's sign is taken for a byte's.
logic [1:0] sgrest_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_sgrest_break=%d", sgrest_break_sim)) sgrest_break_sim = 2'd0;
// synthesis translate_on
wire [2:0]  sg_snt = {st_n0[31] | st_n4[31], st_n0[15] | st_n4[15], st_n0[7] | st_n4[7]};               // SIGMA, CR0
`Z486_KEEP_NODE wire [2:0] sg_sn = {(src_lanes[4] && (sgrest_break_sim != 2'd1)) ? opr_r[31] : (ss_src[31] | ss_dst[31] | ss_rest[31] | sg_snt[2]),
                                    (ss_opr[15] && (sgrest_break_sim != 2'd1)) | (ss_own[1] & (ss_src[15] | ss_dst[15] | ss_rest[15] | sg_snt[1])),
                                    (ss_opr[7]  && (sgrest_break_sim != 2'd1)) | (ss_own[0] & (ss_src[7]  | ss_dst[7]  | ss_rest[7]  | sg_snt[0]))};
wire        sg_f7  = alu_k_fill[0] || ((sgrest_break_sim == 2'd3) && alu_k_fill[1]);
`Z486_KEEP_NODE wire [3:0] sg_fl = sg_kalf & {4{sg_f7 ? sg_sn[0] : alu_k_fill[1] ? sg_sn[1] : sg_sn[2]}};
wire [31:0] sg_mfl = {{16{sg_fl[3]}}, {8{sg_fl[2]}}, {4{sg_fl[1]}}, {4{sg_fl[0]}}};
`Z486_KEEP_NODE wire [31:0] sg_rest = (sg_malo & alu_p_other) | sg_mfl |
                                      ({32{sg_kset}} & (shift_setup_rest | {32{shift_setup_fill && (sgrest_break_sim != 2'd2)}}));
// synthesis translate_off
longint p2i_sgr_n [0:3];
initial for (int k = 0; k < 4; k++) p2i_sgr_n[k] = 0;
always @(posedge clk) if (reset_n && exec) begin
    if ((^{sg_kalf, sg_fl, alu_p_fill} !== 1'bx) && (sg_mfl !== (sg_malf & {32{alu_p_fill}})))
        $fatal(1, "P2I SGREST MISMATCH: the sign fill %08x, before %08x (source %02x, ALU operation %02x, size %0d)", sg_mfl, sg_malf & {32{alu_p_fill}},
               source_live, alu_operation, op_size);
    if (|sg_kalf) begin
        if (alu_k_fill[0]) p2i_sgr_n[0] <= p2i_sgr_n[0] + 1; else if (alu_k_fill[1]) p2i_sgr_n[1] <= p2i_sgr_n[1] + 1; else p2i_sgr_n[2] <= p2i_sgr_n[2] + 1;
    end
    if (sg_kset && shift_setup_fill) p2i_sgr_n[3] <= p2i_sgr_n[3] + 1;
end
final $display("[data_unit] sgrest coverage: fills with a byte's sign %0d, a word's %0d, a dword's %0d, SAR setups with a sign %0d", p2i_sgr_n[0], p2i_sgr_n[1],
               p2i_sgr_n[2], p2i_sgr_n[3]);
// synthesis translate_on
// P2i Lab (tim25, timing only, 2026-12-31): SIGMA and its copy for the shifter (shpre) shared this gate; it stood apart from both registers, with a wire of 0.8 to 1.8 ns to each. Now each has its own.
// Check "P2I SHPRE" (the two registers are equal). +p2i_tim25_break=1 (simulation only, a broken version for it): the copy's gate misses the shifter.
logic [3:0] tim25_brk_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_tim25_break=%d", tim25_brk_sim)) tim25_brk_sim = 4'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] sigma_d  = (sg_msum & alu_p_sum) | ({32{sg_kbar}} & shift_result) | sg_rest | sg_oth;
`Z486_KEEP_NODE wire [31:0] sigma_dl = (sg_msum & alu_p_sum) | ({32{sg_kbar && (tim25_brk_sim != 4'd1)}} & shift_result) | sg_rest | sg_oth;
wire        sgx_odd = sgx_stack && !sg_stack;             // (sigsel) a stack instruction that does not issue after all
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (^{sg_s1, sg_s0, shift_sigma_sel} !== 1'bx) &&
        (sigma_d !== (sg_s1 ? (sg_s0 ? alu_result : p2i_shres) : (sg_s0 ? shift_setup_result : sg_oth))))
        $fatal(1, "P2I SIGSUM MISMATCH: SIGMA %08x, before %08x (selects %b%b, ALU %08x: sum %b other %b fill %b)", sigma_d,
               sg_s1 ? (sg_s0 ? alu_result : p2i_shres) : (sg_s0 ? shift_setup_result : sg_oth), sg_s1, sg_s0, alu_result,
               alu_s_sum, alu_s_other, alu_s_fill);
// synthesis translate_on
// synthesis translate_off
// P2i Lab: SGOVF check, every clock edge out of reset with known selects: in the barrel case (select 2 and none of ldf / stack / gate)
// sigma_d must be shift_result.
always @(posedge clk)
    if (reset_n && (^{shift_sigma_sel, sgx_stack, gate_detect_ns, ldf_sigma_ns} !== 1'bx) && !sgx_stack && !gate_detect_ns &&
        !ldf_sigma_ns && (shift_sigma_sel == 2'd2) && (sigma_d !== p2i_shres))
        $fatal(1, "P2I SGOVF MISMATCH: barrel case sigma_d=%08x shift_result=%08x", sigma_d, p2i_shres);
// synthesis translate_on
wire sg_we = ldf_sigma || sg_stack || gate_detect ||
             (exec && (sg_k1 || sg_k0 || (sg_sel_case && sg_md8 && muldiv_sigma_write) ||
                       (sg_sel_case && sg_fmul)));

// Fault handling has final priority over a current arithmetic result.
always_ff @(posedge clk) begin
    if (!reset_n || any_fault)
        sigma <= 32'd0;
    else if (sg_we)
        sigma <= sigma_d ^ {32{sigsel_junk_sim && sgx_odd}};
end
// P2i Lab (shpre, timing only, 2026-12-29): SIGMA a second time, for the low word of the shifter's packing (shifter.sv). Check "P2I SHPRE" in every clock; +p2i_shpre_break (simulation
// only, a broken version for it): the copy misses the stack's writes.
`Z486_KEEP reg [31:0] sigma_lo;
logic shpre_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_shpre_break")) shpre_break_sim = 1'b1;
always @(posedge clk) if (reset_n && ((sigma_lo !== sigma) || (op_size_sc !== op_size_sh)))
    $fatal(1, "P2I SHPRE MISMATCH: SIGMA's copy %08x, SIGMA %08x; the size's copy %0d, the size %0d", sigma_lo, sigma, op_size_sc, op_size_sh);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n || any_fault)
        sigma_lo <= 32'd0;
    else if (sg_we && !(shpre_break_sim && sg_stack))
        sigma_lo <= sigma_dl ^ {32{sigsel_junk_sim && sgx_odd}};
end

// synthesis translate_off
// P2i Lab: check of the SIGMA rewrite ("P2I SIGMA5 MISMATCH"). p2i_sigma5_old is the old
// always_ff's statement list (its SIGMA writes made blocking assignments to r, r starting at
// the hold value), kept here only. Every edge whose controls are known: the new next state
// must equal the old function on the real current state (no history, so testbench writes
// after reset and uninitialised registers do not matter). From the second edge after the
// first edge with reset_n low: sigma must equal a shadow register run with the old function.
// The two aluop lists must be disjoint (the proof uses it).
function automatic logic [31:0] p2i_sigma5_old(input logic [31:0] hold);
    logic [31:0] r;
    r = hold;
    if (!reset_n) begin
        r = 32'd0;
    end else begin
        if (instr_start && stack_op) begin
            logic [31:0] stack_delta;
            logic [15:0] new_sp;

            stack_delta = stack_data32 ? 32'd4 : 32'd2;
            if (stack32) begin
                r = stack_dir ? forwarded_esp + stack_delta
                                   : forwarded_esp - stack_delta;
            end else begin
                new_sp = stack_dir ? forwarded_esp[15:0] + stack_delta[15:0]
                                   : forwarded_esp[15:0] - stack_delta[15:0];
                r = {forwarded_esp[31:16], new_sp};
            end
        end else if (gate_detect) begin
            r = {16'd0, tmpc[31:16]};
        end else if (exec) begin
            if (shift_sigma_sel == 2'd1)
                r = shift_setup_result;
            else if (shift_sigma_sel == 2'd2)
                r = shift_pre[1] ? shifter_inst.p2i_shdir_ref : shift_result;                     // (shdir)
            else case (aluop)
                ALUJMP_ALU,
                ALUJMP_INCDEC,
                ALUJMP_IMCS,
                ALUJMP_SZ_EXT,
                ALUJMP_AND,
                ALUJMP_OR,
                ALUJMP_XOR,
                ALUJMP_SIGN,
                ALUJMP_ADD,
                ALUJMP_ADC,
                ALUJMP_SUB,
                ALUJMP_CMP,
                ALUJMP_PASS,
                ALUJMP_PASS2,
                ALUJMP_AAAAAS,
                ALUJMP_DAADAS,
                ALUJMP_SERECO: r = alu_result;

                ALUJMP_IMUL3,
                ALUJMP_IMUL4,
                ALUJMP_SZ_EX2,
                ALUJMP_DIV5,
                ALUJMP_PREDIV,
                ALUJMP_IDIV1,
                ALUJMP_IDIV2,
                ALUJMP_DIV7:
                    if (muldiv_sigma_write)
                        r = muldiv_sigma_value;
                default: ;
            endcase
`ifdef P2I_CORE_FAST
            // P2i Lab (fmul): the fast routines' products (sg_fmul, in neither list above).
            if ((shift_sigma_sel != 2'd1) && (shift_sigma_sel != 2'd2) && sg_fmul)
                r = fmul_sigma_value;
`endif
        end

        // P2i Lab: the last word of a descriptor load's skipped tail (5D9: PASS2 of TMPD);
        // LES and its kin take their offset register from it.
        if (ldf_sigma)
            r = tmpd;

        // Fault handling has final priority over a current arithmetic result.
        if (any_fault)
            r = 32'd0;
    end
    p2i_sigma5_old = r;
endfunction
wire [31:0] p2i_sigma5_new = (!reset_n || any_fault) ? 32'd0 : (sg_we ? sigma_d : sigma);
logic [31:0] p2i_sigma5_shadow;
logic        p2i_sigsel_dead = 1'b0;                       // (sigsel)
longint      p2i_sigsel_n = 0;
final $display("[data_unit] sigsel coverage: writes of SIGMA beside a stack instruction that did not issue %0d", p2i_sigsel_n);
logic        p2i_sigma5_on = 1'b0;
always @(posedge clk) begin
    p2i_sigma5_shadow <= p2i_sigma5_old(p2i_sigma5_shadow);
    // (sigsel) a word that writes SIGMA in the clock of a stack instruction that does not issue: SIGMA is dead until it is written again
    if (!reset_n || any_fault)
        p2i_sigsel_dead <= 1'b0;
    else if (sg_we)
        p2i_sigsel_dead <= sgx_odd;
    if (reset_n && !any_fault && sg_we && sgx_odd) begin
        p2i_sigsel_n <= p2i_sigsel_n + 1;
    end
    if (reset_n && sg_we && ((gate_detect !== gate_detect_ns) || (ldf_sigma !== ldf_sigma_ns)) && !sg_stack)
        $fatal(1, "P2I SIGSEL MISMATCH: gate %b %b, descriptor tail %b %b", gate_detect, gate_detect_ns, ldf_sigma, ldf_sigma_ns);
    if (!reset_n)
        p2i_sigma5_on <= 1'b1;
    if ((^{reset_n, any_fault, ldf_sigma, instr_start, stack_op, gate_detect, exec,
           shift_sigma_sel, aluop, muldiv_sigma_write} !== 1'bx) &&
        !(sg_we && sgx_odd) && (p2i_sigma5_new !== p2i_sigma5_old(sigma)))
        $fatal(1, "P2I SIGMA5 MISMATCH: next new=%08x old=%08x (we=%0d s1=%0d s0=%0d sel=%0d aluop=%02x exec=%0d stack=%0d gate=%0d ldf=%0d fault=%0d mdw=%0d)",
               p2i_sigma5_new, p2i_sigma5_old(sigma), sg_we, sg_s1, sg_s0, shift_sigma_sel,
               aluop, exec, sg_stack, gate_detect, ldf_sigma, any_fault, muldiv_sigma_write);
    if (sg_alu17 && sg_md8)
        $fatal(1, "P2I SIGMA5 MISMATCH: aluop %02x in both the ALU and the mul/div lists", aluop);
    if (sg_fmul && (sg_alu17 || sg_md8))
        $fatal(1, "P2I SIGMA5 MISMATCH: fast multiply aluop %02x in the ALU or mul/div list", aluop);
    if (p2i_sigma5_on && (^p2i_sigma5_shadow !== 1'bx) && !p2i_sigsel_dead && (sigma !== p2i_sigma5_shadow))
        $fatal(1, "P2I SIGMA5 MISMATCH: register sigma=%08x shadow of the old one=%08x",
               sigma, p2i_sigma5_shadow);
end
// synthesis translate_on

// Branch control consumes only the selected condition, not the full forwarded
// flags bus. Evaluate it beside the forwarding mux so a just-retired shift or
// ALU result crosses the module boundary as one bit on the redirect path.
// P2i Lab (condlast, timing only, 2026-12-17): the same condition, the zero test and the parity last. They stood in front of the
// select of the flags' writer and of the sixteen conditions, six LUTs behind a shift's or the ALU's result, and the decision
// cancels the next instruction's issue everywhere. Here the two results enter together, gated by the writer and by the operand's
// size (bc_gs the shifter's, bc_gf the ALU's): an OR of 32 bits in two LUTs, a parity of 8 in two, the condition found for both
// answers of the zero test (bc_z0, bc_z1; a parity condition is bc_tp's), one LUT to choose. Check "P2I CONDLAST" (simulation).
// +p2i_condlast_break=N (simulation only, broken versions for it): 1, a dword's zero test without its upper half; 2, the parity
// without bits 7 and 6. (shplain: a shift's value has its own bits for every count, no fill of ones beside it.)
logic [1:0] condlast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_condlast_break=%d", condlast_break_sim)) condlast_break_sim = 2'd0;
// synthesis translate_on
wire [3:0]  bc_cc = instr.branch_condition;
wire        bc_sh = sh_flags_commit && sh_flags_we_zsp;                             // the shifter writes ZF, SF, PF
wire        bc_f2 = !sh_flags_commit && flag2_eflags_p && flag2_zsp_r;              // the ALU (or a direct ALU load) does
`Z486_KEEP_NODE wire [2:0] bc_gs = {3{bc_sh}} & sh_flags_lanes;
`Z486_KEEP_NODE wire [2:0] bc_gf = {3{bc_f2}} & {flag2_size_r[1], flag2_size_r != 2'd0, 1'b1};
wire [31:0] bc_vs = sh_flags_raw, bc_vf = flag2_result_r;
`Z486_KEEP_NODE wire [15:0] bc_n1;                                                  // pairs of bits that are not zero
`Z486_KEEP_NODE wire [3:0]  bc_p1;                                                  // the parity of the low byte's pairs
genvar bc_k;
generate
    for (bc_k = 0; bc_k < 16; bc_k = bc_k + 1) begin : bc_nz
        localparam int L = (bc_k < 4) ? 0 : (bc_k < 8) ? 1 : 2;
        assign bc_n1[bc_k] = ((bc_gs[L] && (|bc_vs[2*bc_k +: 2])) || (bc_gf[L] && (|bc_vf[2*bc_k +: 2]))) &&
                             !((condlast_break_sim == 2'd1) && (L == 2));
    end
    for (bc_k = 0; bc_k < 4; bc_k = bc_k + 1) begin : bc_par
        assign bc_p1[bc_k] = ((bc_gs[0] && (^bc_vs[2*bc_k +: 2])) || (bc_gf[0] && (^bc_vf[2*bc_k +: 2]))) &&
                             !((condlast_break_sim == 2'd2) && (bc_k == 3));
    end
endgenerate
`Z486_KEEP_NODE wire bc_ne = !bc_sh && !bc_f2 && !eflags[6];
`Z486_KEEP_NODE wire [2:0] bc_n2 = {(|bc_n1[15:12]) || bc_ne, |bc_n1[11:6], |bc_n1[5:0]};
`Z486_KEEP_NODE wire bc_cp = bc_cc[3] && !bc_cc[2] && bc_cc[1];                     // JP / JNP
`Z486_KEEP_NODE wire bc_pi = !bc_cc[0] ^ (!bc_sh && !bc_f2 && !eflags[2]);          // the parity of an empty byte is even: PF = 1
`Z486_KEEP_NODE wire bc_tp = bc_cp && (bc_p1[0] ^ bc_p1[1] ^ bc_p1[2] ^ bc_p1[3] ^ bc_pi);
`Z486_KEEP_NODE wire bc_ss = (bc_gs[0] && !bc_gs[1] && bc_vs[7]) || (bc_gs[1] && !bc_gs[2] && bc_vs[15]) ||
                             (bc_gs[2] && bc_vs[31]);
`Z486_KEEP_NODE wire bc_sf = (bc_gf[0] && !bc_gf[1] && bc_vf[7]) || (bc_gf[1] && !bc_gf[2] && bc_vf[15]) ||
                             (bc_gf[2] && bc_vf[31]);
`Z486_KEEP_NODE wire bc_se = !bc_sh && !bc_f2 && eflags[7];
// P2i Lab (bcown, timing only, 2026-12-23): OF and CF for the condition by gates of their own beside it. eflags_fwd's go to every reader of the
// flags, all over the data unit, and the decision waited for that wire. Check "P2I CONDLAST", as before. +p2i_bcown_break=N (simulation only,
// broken versions for it): 1, a shift's OF is not taken; 2, a shift's CF is not.
logic [1:0] bcown_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_bcown_break=%d", bcown_break_sim)) bcown_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire bc_of = sh_flags_commit ? ((sh_flags_we_of && (bcown_break_sim != 2'd1)) ? sh_flags_of : eflags[11]) :
                             flag2_eflags_p  ? flag2_of_r : eflags[11];
`Z486_KEEP_NODE wire bc_cf = (sh_flags_commit && (bcown_break_sim != 2'd2)) ? sh_flags_cf : flag2_eflags_p ? flag2_cf_r : eflags[0];
`Z486_KEEP_NODE wire bc_sx = (bc_cc[2] && bc_of) ^ bc_cc[0];                        // JS, JL, JLE: SF, against OF but for JS
wire        bc_s0 = bc_cc[3] && (bc_cc[2] || !bc_cc[1]);                            // the sign decides when ZF = 0: JS, JL, JLE
wire        bc_s1 = bc_cc[3] && !bc_cc[1];                                          //   when ZF = 1: JS, JL
wire        bc_e0 = bc_cp ? 1'b0 : (bc_cc[3:1] == 3'd0) ? (bc_of ^ bc_cc[0]) :
                    (bc_cc[3:1] == 3'd2) ? bc_cc[0] : (bc_cf ^ bc_cc[0]);           // JO; JE; JB, JBE   (bcown)
wire        bc_e1 = bc_cp ? 1'b0 : (bc_cc[3:1] == 3'd0) ? (bc_of ^ bc_cc[0]) :
                    (bc_cc[3:1] == 3'd1) ? (bc_cf ^ bc_cc[0]) : !bc_cc[0];          // JO; JB; JE, JBE, JLE
`Z486_KEEP_NODE wire bc_z0 = bc_s0 ? (bc_ss || bc_sf || bc_se) ^ bc_sx : bc_e0;
`Z486_KEEP_NODE wire bc_z1 = bc_s1 ? (bc_ss || bc_sf || bc_se) ^ bc_sx : bc_e1;
assign branch_condition_true = ((|bc_n2) ? bc_z0 : bc_z1) || bc_tp;
// P2i Lab (flushtwo, timing only, 2026-12-17): the zero test a second time, for the flush that the x87, the paging unit and the data
// pipeline see (q_flush_be). The prefetch unit, which turns round on a taken branch, sits at the other end of the chip and draws
// the first one to itself: the decision went there and came back. Written the other way round (pairs of bits that are zero), or
// the synthesis would take the first one's gates. Check "P2I FLUSHTWO MISMATCH". +p2i_flushtwo_break=1 (simulation only, a broken
// version for it): the last two bits are not looked at.
logic [1:0] flushtwo_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_flushtwo_break=%d", flushtwo_break_sim)) flushtwo_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [15:0] be_z1;
generate
    for (bc_k = 0; bc_k < 16; bc_k = bc_k + 1) begin : be_nz
        localparam int LB = (bc_k < 4) ? 0 : (bc_k < 8) ? 1 : 2;
        assign be_z1[bc_k] = (!(bc_gs[LB] && (|bc_vs[2*bc_k +: 2])) && !(bc_gf[LB] && (|bc_vf[2*bc_k +: 2]))) ||
                             ((flushtwo_break_sim == 2'd1) && (bc_k == 0));
    end
endgenerate
`Z486_KEEP_NODE wire be_nn = bc_sh || bc_f2 || eflags[6];
`Z486_KEEP_NODE wire [2:0] be_z2 = {(&be_z1[15:12]) && be_nn, &be_z1[11:6], &be_z1[5:0]};
assign branch_condition_be = ((&be_z2) ? bc_z1 : bc_z0) || bc_tp;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (branch_condition_be !== branch_condition_true))
        $fatal(1, "P2I FLUSHTWO MISMATCH: condition %0d is %b, for the prefetch unit %b (shifter %b %08x, ALU %b %08x size %0d)",
               instr.branch_condition, branch_condition_be, branch_condition_true, bc_sh, sh_flags_raw, bc_f2, flag2_result_r, flag2_size_r);
// synthesis translate_on
// synthesis translate_off
wire        p2i_bc_old = condition_true(instr.branch_condition, eflags_fwd);
longint     p2i_bc_sh_n = 0, p2i_bc_f2_n = 0;
always @(posedge clk)
    if (reset_n) begin
        if (branch_condition_true !== p2i_bc_old)
            $fatal(1, "P2I CONDLAST MISMATCH: condition %0d is %b, before %b (shifter %b %08x lanes %b, ALU %b %08x size %0d, flags %08x)",
                   instr.branch_condition, branch_condition_true, p2i_bc_old, bc_sh, sh_flags_raw, sh_flags_lanes,
                   bc_f2, flag2_result_r, flag2_size_r, eflags_fwd);
        if (bc_sh) p2i_bc_sh_n <= p2i_bc_sh_n + 1;
        if (bc_f2) p2i_bc_f2_n <= p2i_bc_f2_n + 1;
    end
final $display("[data_unit] condlast coverage: conditions on a shift's flags %0d, on the ALU's %0d", p2i_bc_sh_n, p2i_bc_f2_n);
// synthesis translate_on

always_ff @(posedge clk) begin
    if (!reset_n) begin
        countr <= 32'd0;
    end else if (interrupt_entry) begin
        countr[4:0] <= 5'd0;
    end else if (gate_detect) begin
        countr <= {16'd0, tmpc[31:16]};
    end else if (muldiv_counter_early_exit) begin
        countr[4:0] <= 5'd0;
    end else if (exec) begin
        if (aluop == ALUJMP_LDCNTR)
            countr <= alu_source[5] ? {26'd0, alu_source_value_live[5:0]}
                                    : alu_source_value_live;
        else if ((aluop == ALUJMP_DECNTR) || fmv_count || scd_word)
            // P2i Lab (fmv): one element, or the elements of a double word (4 bytes, 2 words, 1 double word);
            // (scd) or what REP SCAS's short loop passed (scd_sub), nothing in the 23D behind it
            countr <= countr - {29'd0, scd_word ? scd_sub :
                                       {fmv_count && (op_size == 2'd0), fmv_count && (op_size == 2'd1),
                                        fmv_count ? op_size[1] : !scd_nodec}};
        else if (dest == DEST_COUNT5)
            countr <= {27'd0, dest_value[4:0]};
        else if (dest == DEST_COUNTR)
            countr <= dest_value;
        else if ((repeat_active &&
                  (aluop == ALUJMP_DIV7 || aluop == ALUJMP_IMUL3 ||
                   aluop == ALUJMP_IMUL4)) || (aluop == ALUJMP_PREDIV))         // P2i Lab (idivs): PREDIV, which does not repeat, has made a bit
`ifdef P2I_CORE_FAST
            countr[4:0] <= countr[4:0] - (div_dbl ? 5'd2 : 5'd1);                // P2i Lab (div2, mul_div.sv)
`else
            countr[4:0] <= countr[4:0] - 5'd1;
`endif
    end
end

always_ff @(posedge clk) begin
    if (instr_start_jcc) begin                                                   // (issown)
        if (next_instr.branch_rel8)
            alu_src_hold <= {{24{next_instr.displacement[7]}},
                             next_instr.displacement[7:0]};
        else
            alu_src_hold <= next_instr.displacement;
    end else if (!((instr.rel_branch_kind == REL_BRANCH_JCC) && uc_active)) begin
        alu_src_hold <= alu_src;
    end
end

// synthesis translate_off
longint     p2i_iso_j = 0;                       // P2i Lab (issown)
always @(posedge clk) if (reset_n) begin
    if (instr_start_jcc !== (instr_start && !halted && (next_instr.rel_branch_kind == REL_BRANCH_JCC)))
        $fatal(1, "P2I ISSOWN MISMATCH: a Jcc issues %b, before %b (the issue %b)", instr_start_jcc,
               instr_start && !halted && (next_instr.rel_branch_kind == REL_BRANCH_JCC), instr_start);
    if (instr_start_rx !== instr_start)
        $fatal(1, "P2I ISSOWN MISMATCH: an issue %b, for the operands' numbers %b", instr_start, instr_start_rx);
    if (instr_start_jcc) p2i_iso_j <= p2i_iso_j + 1;
end
final $display("[data_unit] issown coverage: issues of a Jcc %0d", p2i_iso_j);
// synthesis translate_on

// P2i Lab (aluslot2, the Fast core, 2026-12-04): a flag writer that took a direct ALU load's slot
// (z486.sv, slot2_writer: ADD / OR / AND / SUB / XOR / CMP / TEST / NEG / INC / DEC on registers or an
// immediate) executes in the load's write-back cycle, so both commit flags on the same edge. The writer
// is the younger instruction: its flags win, and the load's carry stays when the writer keeps CF (INC /
// DEC: update_carry 0). Without aluslot2 no flag writer executes beside the load's commit (checked
// below, "P2I ALUSLOT2"). Broken versions for the check (simulation): +p2i_aluslot2_break keeps the
// load's priority (the writer's flags are lost), +p2i_aluslot2_stalecf gives INC / DEC the stale carry
// of the forwarded flags. Always the load's priority in the other cores.
logic aluslot2_break_sim = 1'b0;
logic aluslot2_stalecf_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_aluslot2_break")) aluslot2_break_sim = 1'b1;
initial if ($test$plusargs("p2i_aluslot2_stalecf")) aluslot2_stalecf_sim = 1'b1;
// synthesis translate_on
// P2i Lab (slotlim, a correction, the Fast core, 2026-12-24): THE WRITER DOES NOT WIN WHEN IT IS REFUSED. One that ends beyond the code segment's limit, or is longer
// than 15 bytes, raises its #GP(0) in this very clock (first_lim), but its flags took the place of the load's: they went into the saved copy of EFLAGS, and the
// fault's frame held them. A real processor's frame holds the load's. Check "P2I SLOTLIM" (simulation). Program tests/p2i/p2i_slotlim. +p2i_slotlim_off (simulation):
// as before, the check is silent; +p2i_slotlim_break (simulation only, a broken version for it): as before.
logic slotlim_off_sim = 1'b0, slotlim_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_slotlim_off")) slotlim_off_sim = 1'b1;
initial if ($test$plusargs("p2i_slotlim_break")) slotlim_break_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire flag2_exec_wins = exec && update_arch_flags && !(first_lim && !slotlim_off_sim && !slotlim_break_sim) && !aluslot2_break_sim;
`else
wire flag2_exec_wins = 1'b0;
`endif
wire flag2_from_load    = load_wb_alu_commit && !flag2_exec_wins;
`ifdef P2I_CORE_FAST
wire flag2_cf_from_load = load_wb_alu_commit &&            // P2i Lab (sbbs): the SBB's CF is the load's
                          (!flag2_exec_wins || (!update_carry && !aluslot2_stalecf_sim) || sbbs_flags);
wire flag2_af_exec      = sbbs_flags ? load_wb_alu_flags[0] : shl1_af ? eflags_fwd[4] : alu_flags[4];      // (shl1)
`else
wire flag2_cf_from_load = load_wb_alu_commit &&
                          (!flag2_exec_wins || (!update_carry && !aluslot2_stalecf_sim));
wire flag2_af_exec      = alu_flags[4];
`endif

// P2i Lab (sigsum): the value for the flags, the ALU's sum in the last LUT; a direct ALU load's result, or SBB r,r's (sbbs).
wire f2_alu = !flag2_from_load && !sbbs_sel;
`Z486_KEEP_NODE wire [3:0] f2_ksum = {4{f2_alu}} & alu_s_sum & {sigsum_break_sim != 2'd3, 3'b111};
`Z486_KEEP_NODE wire [3:0] f2_kalo = {4{f2_alu}} & alu_s_other;
`Z486_KEEP_NODE wire [3:0] f2_kalf = {4{!sbbs_sel}} & alu_s_fill;                          // (f2gate)
wire [31:0] f2_msum = {{16{f2_ksum[3]}}, {8{f2_ksum[2]}}, {4{f2_ksum[1]}}, {4{f2_ksum[0]}}};
wire [31:0] f2_malo = {{16{f2_kalo[3]}}, {8{f2_kalo[2]}}, {4{f2_kalo[1]}}, {4{f2_kalo[0]}}};
wire [31:0] f2_malf = {{16{f2_kalf[3]}}, {8{f2_kalf[2]}}, {4{f2_kalf[1]}}, {4{f2_kalf[0]}}};
// P2i Lab (f2gate, timing only, both cores, 2026-12-24): A LOAD'S RESULT OR THE WORD'S, FOR THE FLAGS. Whether a word runs beside the load's commit
// waits for the stall. The answer gated SBB's ones and the ALU's fill, each in a gate of its own in front of the one that takes the load's result: four
// gates behind the stall. It enters that one alone now (five inputs a bit), beside the selects of the sum and of the other operations. The same
// function. Check "P2I SIGSUM", whenever the value is taken. +p2i_f2gate_break=N (simulation only, broken versions for it): 1, SBB's ones
// go in beside a load's result; 2, the ALU's fill does.
logic [1:0] f2gate_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_f2gate_break=%d", f2gate_break_sim)) f2gate_break_sim = 2'd0;
longint p2i_f2g_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n && load_wb_alu_commit) begin
    p2i_f2g_n[flag2_from_load ? 0 : 1] <= p2i_f2g_n[flag2_from_load ? 0 : 1] + 1;
    if (flag2_from_load && sbbs_sel && load_wb_alu_flags[0]) p2i_f2g_n[2] <= p2i_f2g_n[2] + 1;
    if (flag2_from_load && ((f2_malf & {32{alu_p_fill}}) != 32'd0)) p2i_f2g_n[3] <= p2i_f2g_n[3] + 1;
end
final $display("[data_unit] f2gate coverage: a load's result to the flags %0d, a younger word's beside it %0d; its result beside a waiting SBB %0d, beside a word that fills %0d",
               p2i_f2g_n[0], p2i_f2g_n[1], p2i_f2g_n[2], p2i_f2g_n[3]);
// synthesis translate_on
wire        f2_sbo  = sbbs_sel && load_wb_alu_flags[0];
wire        f2_xs   = !flag2_from_load || (f2gate_break_sim == 2'd1);
wire        f2_xf   = !flag2_from_load || (f2gate_break_sim == 2'd2);
`Z486_KEEP_NODE wire [31:0] f2_rest = ({32{flag2_from_load}} & load_wb_alu_result) | ({32{f2_xf}} & f2_malf & {32{alu_p_fill}}) | {32{f2_xs && f2_sbo}};
wire [31:0] f2_d = (f2_msum & alu_p_sum) | (f2_malo & alu_p_other) | f2_rest;
// synthesis translate_off
always @(posedge clk)
    if (reset_n && ((exec && flag2_class_uc) || load_wb_alu_commit) &&
        (f2_d !== (flag2_from_load ? load_wb_alu_result : sbbs_sel ? {32{load_wb_alu_flags[0]}} : alu_result)))
        $fatal(1, "P2I SIGSUM MISMATCH: flags' value %08x, before %08x (load %b sbb %b, ALU %08x)", f2_d,
               flag2_from_load ? load_wb_alu_result : sbbs_sel ? {32{load_wb_alu_flags[0]}} : alu_result, flag2_from_load, sbbs_sel, alu_result);
// synthesis translate_on

always_ff @(posedge clk) begin
    if (!reset_n) begin
        flag2_eflags_p  <= 1'b0;
        flag2_ucflags_p <= 1'b0;
    end else begin
        flag2_eflags_p  <= (exec && update_arch_flags) || load_wb_alu_commit;
        flag2_ucflags_p <= (exec && flag2_class_uc) || load_wb_alu_commit;
        if ((exec && flag2_class_uc) || load_wb_alu_commit) begin
            flag2_result_r <= f2_d;                                                         // P2i Lab (sigsum)
            flag2_cf_r     <= flag2_cf_from_load ? load_wb_alu_flags[0]
                                                 : alu_flags[0];
            flag2_af_r     <= flag2_from_load ? load_wb_alu_flags[4]
                                              : flag2_af_exec;
            flag2_of_r     <= flag2_from_load ? load_wb_alu_flags[11]
                                              : alu_flags[11];
            flag2_zsp_r    <= flag2_from_load ? 1'b1 : (alu_zsp_update && !rcl1_zk);           // (shl1)
            flag2_size_r   <= flag2_from_load ? load_wb_size : op_size;
        end
    end
end

`ifdef P2I_CORE_FAST
// synthesis translate_off
// P2I SLOTLIM: beside a refused instruction the flags' register takes the load's result, carry, auxiliary carry and overflow
logic        p2i_sll_r = 1'b0;
logic [34:0] p2i_sll_v = 35'd0;
longint      p2i_sll_n = 0;
always @(posedge clk) begin
    p2i_sll_r <= reset_n && load_wb_alu_commit && exec && update_arch_flags && first_lim && !slotlim_off_sim;
    p2i_sll_v <= {load_wb_alu_flags[0], load_wb_alu_flags[4], load_wb_alu_flags[11], load_wb_alu_result};
    if (p2i_sll_r) p2i_sll_n <= p2i_sll_n + 1;
    if (p2i_sll_r && ({flag2_cf_r, flag2_af_r, flag2_of_r, flag2_result_r} !== p2i_sll_v))
        $fatal(1, "P2I SLOTLIM MISMATCH: flags of a refused instruction %b%b%b %08x, the load's %b%b%b %08x", flag2_cf_r, flag2_af_r, flag2_of_r, flag2_result_r,
               p2i_sll_v[34], p2i_sll_v[33], p2i_sll_v[32], p2i_sll_v[31:0]);
end
final $display("[data_unit] slotlim coverage: refused flag writers beside an ALU load's commit %0d", p2i_sll_n);
// P2I ALUSLOT2: an instruction that commits flags beside an ALU load's commit is a slot taker of the
// aluslot2 rule: never with +p2i_aluslot2_off, never a carry reader (ADC / SBB) or an operation whose
// flags do not all come from its result (ZSP); or SBB r,r of one register (sbbs).
logic p2i_aluslot2_off_du = 1'b0;
initial if ($test$plusargs("p2i_aluslot2_off")) p2i_aluslot2_off_du = 1'b1;
always @(posedge clk) begin
    if (reset_n && load_wb_alu_commit && exec && update_arch_flags && !sbbs_now &&
        (p2i_aluslot2_off_du || !flag2_class_uc || !alu_zsp_update ||
         (aluop == ALUJMP_ADC) || (aluop == ALUJMP_AAAAAS) || (aluop == ALUJMP_DAADAS) ||
         (alu_operation == ALU_ADC) || (alu_operation == ALU_SBB)))
        $fatal(1, "P2I ALUSLOT2: a flag writer commits beside an ALU load: aluop %02x op %02x zsp %b off %b",
               aluop, alu_operation, alu_zsp_update, p2i_aluslot2_off_du);
end
// synthesis translate_on
`endif

`ifdef P2I_CORE_FAST
// synthesis translate_off
// P2I SHL1: such an instruction's result and flags against a shift by one bit, made here from its operand and the flags before it.
wire  [31:0] p2i_s1_m = (op_size == 2'd0) ? 32'h0000_00FF : (op_size == 2'd1) ? 32'h0000_FFFF : 32'hFFFF_FFFF;
wire  [31:0] p2i_s1_t = (op_size == 2'd0) ? 32'h0000_0080 : (op_size == 2'd1) ? 32'h0000_8000 : 32'h8000_0000;
wire  [31:0] p2i_s1_v = {alu_dst[30:0], rcl1_ex_r && eflags_fwd[0]} & p2i_s1_m;
wire         p2i_s1_c = |(alu_dst & p2i_s1_t);
wire         p2i_s1_x = exec && update_arch_flags && shl1_ex_r;
logic        p2i_s1_r = 1'b0;
logic  [5:0] p2i_s1_f = 6'd0;                    // OF SF ZF AF PF CF, as they must be a clock later
longint      p2i_s1_n [0:5] = '{default: 0};
always @(posedge clk) begin
    p2i_s1_r <= reset_n && p2i_s1_x && !load_wb_alu_commit;
    p2i_s1_f <= {(|(p2i_s1_v & p2i_s1_t)) ^ p2i_s1_c, rcl1_ex_r ? eflags_fwd[7:6] : {|(p2i_s1_v & p2i_s1_t), p2i_s1_v == 32'd0}, eflags_fwd[4],
                 rcl1_ex_r ? eflags_fwd[2] : ~^p2i_s1_v[7:0], p2i_s1_c};
    if (reset_n && p2i_s1_x) begin
        if ((dest != DEST_USTEP_ALU) || (alu_operation != (rcl1_ex_r ? ALU_ADC : ALU_ADD)) || (src_reg_sel_r != dst_reg_sel_r) || !recipe_state.hardwired ||
            load_wb_alu_commit)
            $fatal(1, "P2I SHL1: dest %02x op %02x r%0d r%0d, beside an ALU load's end %b", dest, alu_operation, src_reg_sel_r, dst_reg_sel_r, load_wb_alu_commit);
        if (((alu_result ^ p2i_s1_v) & p2i_s1_m) != 32'd0)
            $fatal(1, "P2I SHL1 MISMATCH: %08x by one bit (size %0d, RCL %b, carry %b) gives %08x", alu_dst, op_size, rcl1_ex_r, eflags_fwd[0], alu_result);
        p2i_s1_n[rcl1_ex_r ? 1 : 0] <= p2i_s1_n[rcl1_ex_r ? 1 : 0] + 1;
        if (rcl1_ex_r && eflags_fwd[0]) p2i_s1_n[2] <= p2i_s1_n[2] + 1;
        if (eflags_fwd[4]) p2i_s1_n[3] <= p2i_s1_n[3] + 1;
        if (flag2_eflags_p || sh_flags_commit) p2i_s1_n[4] <= p2i_s1_n[4] + 1;
        if (op_size == 2'd0) p2i_s1_n[5] <= p2i_s1_n[5] + 1;
    end
    if (reset_n && p2i_s1_r && ({eflags_fwd[11], eflags_fwd[7:6], eflags_fwd[4], eflags_fwd[2], eflags_fwd[0]} !== p2i_s1_f))
        $fatal(1, "P2I SHL1 MISMATCH: flags OF SF ZF AF PF CF %b, a shift's %b", {eflags_fwd[11], eflags_fwd[7:6], eflags_fwd[4], eflags_fwd[2], eflags_fwd[0]}, p2i_s1_f);
end
final $display("[data_unit] shl1 coverage: SHL r,1 %0d, RCL r,1 %0d (%0d with a carry), AF set %0d, right behind a writer of flags %0d, bytes %0d", p2i_s1_n[0], p2i_s1_n[1],
               p2i_s1_n[2], p2i_s1_n[3], p2i_s1_n[4], p2i_s1_n[5]);
// synthesis translate_on
`endif

always_comb begin
    if (sh_flags_commit) begin
        eflags_fwd = {eflags[31:12],
                      sh_flags_we_of ? sh_flags_of : eflags[11],
                      eflags[10:8],
                      sh_flags_we_zsp ? sh_flags_sf : eflags[7],
                      sh_flags_we_zsp ? sh_flags_zf : eflags[6],
                      eflags[5:3],
                      sh_flags_we_zsp ? sh_flags_pf : eflags[2],
                      eflags[1], sh_flags_cf};
    end else if (flag2_eflags_p) begin
        eflags_fwd = {eflags[31:12], flag2_of_r, eflags[10:8],
                      flag2_zsp_r ? flag2_sf : eflags[7],
                      flag2_zsp_r ? flag2_zf : eflags[6],
                      eflags[5], flag2_af_r, eflags[3],
                      flag2_zsp_r ? flag2_pf : eflags[2],
                      eflags[1], flag2_cf_r};
    end else begin
        eflags_fwd = eflags;
    end

end

`ifdef P2I_CORE_FAST
// P2i Lab (fmul): +p2i_fmul_race (simulation, a broken version for the check) drops the CF / OF
// copy at the end of the block below (and hardwired_control.sv's jcc_unsafe term).
logic fmul_race_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fmul_race")) fmul_race_sim = 1'b1;
// synthesis translate_on
`endif
logic ucflg_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ucflg_break")) ucflg_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (dulast): bits 11, 7, 6, 4, 2, 0 as the next clock has them if the next instruction issues now (ucf_i: EFLAGS and what is on its way
// there) and if it does not (ucf_n: uc_flags and what is on its way there); the rules are those of the former block, kept below as the check
wire        ucf_f2i = flag2_ucflags_p && (flag2_eflags_p || ucflg_break_sim);        // (ucflg)
wire        ucf_shi = sh_flags_commit && (dulast_break_sim != 3'd3);
`ifdef P2I_CORE_FAST
wire        ucf_mul = shift_exec_ns && (aluop == ALUJMP_USTEP_IMUL_FLAGS) && !fmul_race_sim;         // (fmul)
`else
wire        ucf_mul = 1'b0;
`endif
wire        ucf_cy  = exec && shift_uc_carry;
`Z486_KEEP_NODE wire       ucf_bt = exec && (aluop == ALUJMP_BITTST) && !shift_uc_carry && (dulast_break_sim != 3'd4);
`Z486_KEEP_NODE wire [5:0] ucf_i = {ucf_mul ? muldiv_imul_overflow : (ucf_shi && sh_flags_we_of) ? sh_flags_of : ucf_f2i ? flag2_of_r : eflags[11],
                                    (ucf_shi && sh_flags_we_zsp) ? sh_flags_sf : (ucf_f2i && flag2_zsp_r) ? flag2_sf : eflags[7],
                                    (ucf_shi && sh_flags_we_zsp) ? sh_flags_zf : (ucf_f2i && flag2_zsp_r) ? flag2_zf : eflags[6],
                                    ucf_f2i ? flag2_af_r : eflags[4],
                                    (ucf_shi && sh_flags_we_zsp) ? sh_flags_pf : (ucf_f2i && flag2_zsp_r) ? flag2_pf : eflags[2],
                                    ucf_mul ? muldiv_imul_overflow : ucf_shi ? sh_flags_cf : ucf_f2i ? flag2_cf_r : eflags[0]};
`Z486_KEEP_NODE wire [5:0] ucf_n = {(ucf_mul && pipeline_advance) ? muldiv_imul_overflow :
                                    (sh_flags_commit && sh_flags_we_of) ? sh_flags_of : flag2_ucflags_p ? flag2_of_r : uc_flags[11],
                                    (sh_flags_commit && sh_flags_we_zsp) ? sh_flags_sf : (flag2_ucflags_p && flag2_zsp_r) ? flag2_sf : uc_flags[7],
                                    (sh_flags_commit && sh_flags_we_zsp) ? sh_flags_zf : (flag2_ucflags_p && flag2_zsp_r) ? flag2_zf : uc_flags[6],
                                    flag2_ucflags_p ? flag2_af_r : uc_flags[4],
                                    (sh_flags_commit && sh_flags_we_zsp) ? sh_flags_pf : (flag2_ucflags_p && flag2_zsp_r) ? flag2_pf : uc_flags[2],
                                    (ucf_mul && pipeline_advance) ? muldiv_imul_overflow :
                                    ucf_cy ? ((op_size == 2'd0) ? tmpb[7] : (op_size == 2'd1) ? tmpb[15] : tmpb[31]) :
                                    sh_flags_commit ? sh_flags_cf : flag2_ucflags_p ? flag2_cf_r : uc_flags[0]};
always_ff @(posedge clk) begin
    if (!reset_n) begin
        uc_flags <= 32'h0000_0002;
    end else begin
        if (instr_start) uc_flags <= eflags;
        {uc_flags[11], uc_flags[7], uc_flags[6], uc_flags[4], uc_flags[2]} <= instr_start ? ucf_i[5:1] : ucf_n[5:1];
        uc_flags[0] <= instr_start ? ucf_i[0] : ucf_bt ? shift_bit_test_cf : ucf_n[0];
    end
end
// synthesis translate_off
// P2I DULAST: the former block
logic [31:0] p2i_ucf;
longint      p2i_ucf_n = 0;
always_ff @(posedge clk) begin
    if (!reset_n) begin
        p2i_ucf <= 32'h0000_0002;
    end else begin
        if (instr_start)
            p2i_ucf <= eflags;
        // P2i Lab (ucflg, a correction, 2026-12-17): the flags of an addition that a word makes for itself (an address, a
        // pointer) are the microcode's own: in the clock in which the next instruction takes its copy of EFLAGS they must not
        // take its place. They did when that instruction issues one clock behind such a word (a JMP to a kept target, dtc):
        // SALC and INTO, whose first words test these flags, saw the addition's carry and overflow. Check "P2I UCFLG"
        // (z486.sv). +p2i_ucflg_break (simulation only): as before.
        if (flag2_ucflags_p && (flag2_eflags_p || !instr_start || ucflg_break_sim)) begin
            p2i_ucf[0]  <= flag2_cf_r;
            p2i_ucf[4]  <= flag2_af_r;
            p2i_ucf[11] <= flag2_of_r;
            if (flag2_zsp_r) begin
                p2i_ucf[2] <= flag2_pf;
                p2i_ucf[6] <= flag2_zf;
                p2i_ucf[7] <= flag2_sf;
            end
        end
        if (sh_flags_commit) begin
            p2i_ucf[0] <= sh_flags_cf;
            if (sh_flags_we_zsp) begin
                p2i_ucf[2] <= sh_flags_pf;
                p2i_ucf[6] <= sh_flags_zf;
                p2i_ucf[7] <= sh_flags_sf;
            end
            if (sh_flags_we_of)
                p2i_ucf[11] <= sh_flags_of;
        end
        if (!instr_start && exec) begin
            case (aluop)
                ALUJMP_BITTST: p2i_ucf[0] <= shift_bit_test_cf;
                default: ;
            endcase
        end
        if (!instr_start && exec && shift_uc_carry)
            p2i_ucf[0] <= op_size == 2'd0 ? tmpb[7] :
                           op_size == 2'd1 ? tmpb[15] : tmpb[31];
`ifdef P2I_CORE_FAST
        // P2i Lab (fmul, the Fast core, 2026-12-05): the fast IMUL r,r/m(,imm) routines (0F AF,
        // 69, 6B) set CF / OF in their RNI delay slot (USTEP_IMUL_FLAGS), the successor's
        // instr_start, whose copy above takes EFLAGS before that edge's write: the microcode
        // flags take CF / OF from the product as EFLAGS does (the successor's JNO / JNC / JG
        // tests: INTO, ...). In the other USTEP_IMUL_FLAGS words (F6 / F7's RNI word, the 386
        // routine's 1B6) the same values, copied again at the next instr_start.
        if (exec && (aluop == ALUJMP_USTEP_IMUL_FLAGS) && !fmul_race_sim) begin
            p2i_ucf[0]  <= muldiv_imul_overflow;
            p2i_ucf[11] <= muldiv_imul_overflow;
        end
`endif
    end
end

always @(posedge clk) if (reset_n) begin
    if ((p2i_ucf !== uc_flags) && (^p2i_ucf !== 1'bx))
        $fatal(1, "P2I DULAST MISMATCH: the microcode's flags %08x, before %08x", uc_flags, p2i_ucf);
    if (instr_start && (sh_flags_commit || flag2_ucflags_p)) p2i_ucf_n <= p2i_ucf_n + 1;
end
final $display("[data_unit] dulast coverage: shifts' results %0d, held loads %0d, loads that end without an issue %0d, bit tests %0d; flags taken at an issue beside an older write %0d",
               p2i_dul_n[0], p2i_dul_n[1], p2i_dul_n[2], p2i_dul_n[3], p2i_ucf_n);
// synthesis translate_on

logic flg1_break1_sim = 1'b0;              // (flg1, below: +p2i_flg1_break=1)
// synthesis translate_off
initial if ($test$plusargs("p2i_flg1_break=1")) flg1_break1_sim = 1'b1;
// synthesis translate_on
logic imulfl_break_sim = 1'b0;             // (imulfl, below)
// synthesis translate_off
initial if ($test$plusargs("p2i_imulfl_break")) imulfl_break_sim = 1'b1;
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n) begin
        eflags <= 32'h0000_0002;
        clear_if_pending <= 1'b0;
    end else begin
        if (instr_start && !halted)
            clear_if_pending <= 1'b0;

        if (flag2_eflags_p) begin
            eflags[0]  <= flag2_cf_r;
            eflags[1]  <= 1'b1;
            eflags[4]  <= flag2_af_r;
            eflags[11] <= flag2_of_r;
            if (flag2_zsp_r) begin
                eflags[2] <= flag2_pf;
                eflags[6] <= flag2_zf;
                eflags[7] <= flag2_sf;
            end
        end

        if (sh_flags_commit) begin
            eflags[0] <= sh_flags_cf;
            if (sh_flags_we_zsp) begin
                eflags[2] <= sh_flags_pf;
                eflags[6] <= sh_flags_zf;
                eflags[7] <= sh_flags_sf;
            end
            if (sh_flags_we_of)
                eflags[11] <= sh_flags_of;
        end

        if (exec) begin
            case (aluop)
                ALUJMP_FLGOPS: begin
                    case (instr.flag_op)
`ifdef P2I_CORE_FAST
                        // P2i Lab (flg1): on one word it follows the ALU or a shift at once: their carry is on its way to EFLAGS
                        FLAG_OP_CMC: eflags[0]  <= flg1_break1_sim ? ~eflags[0] : ~eflags_fwd[0];
`else
                        FLAG_OP_CMC: eflags[0]  <= ~eflags[0];
`endif
                        FLAG_OP_CLC: eflags[0]  <= 1'b0;
                        FLAG_OP_STC: eflags[0]  <= 1'b1;
                        FLAG_OP_CLI: eflags[9]  <= 1'b0;
                        FLAG_OP_STI: eflags[9]  <= 1'b1;
                        FLAG_OP_CLD: eflags[10] <= 1'b0;
                        FLAG_OP_STD: eflags[10] <= 1'b1;
                        default: ;
                    endcase
                end
                ALUJMP_BITTST: eflags[0] <= shift_bit_test_cf;
                ALUJMP_DIV5: begin
                    // Unsigned DIV leaves the last divide step's flags, as
                    // the 386 does; IDIV and AAM keep the older behaviour.
                    if (instr.div_quotient_zf)
                        {eflags[11], eflags[7], eflags[6], eflags[4], eflags[2], eflags[0]} <=
                            muldiv_div_flags;
                    else
                        eflags[0] <= 1'b0;
                end
                ALUJMP_CLZF: eflags[6] <= 1'b0;
                ALUJMP_SEZF: eflags[6] <= 1'b1;
                ALUJMP_CLI: clear_if_pending <= 1'b1;
                ALUJMP_FLGSBA: if (!ifpend_off_sim) clear_if_pending <= 1'b0;                        // (ifpend)
                ALUJMP_CLT: begin
                    eflags[8] <= 1'b0;
                    if (clear_if_pending)
                        eflags[9] <= 1'b0;
                    clear_if_pending <= 1'b0;
                end
                ALUJMP_SHIFT2: ;
                ALUJMP_SHIFT: ;
                ALUJMP_USTEP_AAD_SHIFT: eflags[0] <= 1'b0;
                ALUJMP_SZ_EX2,
                ALUJMP_IMCS: begin
                    eflags[0]  <= muldiv_flag_overflow;
                    eflags[11] <= muldiv_flag_overflow;
                end
                ALUJMP_USTEP_IMUL_FLAGS: ;                             // (imulfl: at the end)
                default: ;
            endcase

            if (dest == DEST_FLAGSL)
                eflags[7:0] <= (dest_value[7:0] & 8'hD5) | 8'h02;

            if (dest == DEST_FLAGS) begin
                // POPFD's microcode forces BITS16 before FLAGS writeback;
                // retain the decoded width for the 486-only AC bit.
                if (instr.data32)
                    eflags[18] <= dest_value[18];
                if (instr.data32)
                    eflags[21] <= dest_value[21] && ef_id[21];              // P2i Lab (p5)
                // P2i Lab (iretrf, 2026-12-23): IRETD BRINGS RF BACK IN EVERY MODE AND AT EVERY LEVEL. It did so at level 0 in protected mode
                // only: in real mode, in virtual-8086 mode with IOPL 3 and at level 3 the handler of an instruction breakpoint could not go
                // past it, the same #DB came again for ever. The 80386's own microcode keeps the bit in those modes (the mask 5FFFFh of the
                // word A93), Intel's description of IRET loads it at every level, and a later processor does. POPFD does not: its words are
                // 16-bit ones here. +p2i_iretrf_off (simulation only): as before. Program: p2i_iretrf.
                if (is_dword && (!iretrf_off_sim || (pe && (cpl == 2'b00))))
                    eflags[16] <= dest_value[16];

                if (pe) begin
                    eflags[7:0]   <= (dest_value[7:0] & 8'hD5) | 8'h02;
                    eflags[8]     <= dest_value[8];
                    eflags[9]     <= cpl <= eflags[13:12] ?
                                     dest_value[9] : eflags[9];
                    eflags[11:10] <= dest_value[11:10];
                    eflags[13:12] <= cpl == 2'b00 ?
                                     dest_value[13:12] : eflags[13:12];
                    eflags[14]    <= dest_value[14];
                    if (is_dword && cpl == 2'b00)
                        eflags[17] <= dest_value[17];
                end else begin
                    eflags[15:0] <= (dest_value[15:0] & 16'h7FD5) | 16'h0002;
                end
            end

            if (dest == DEST_EFLAGS)
                eflags <= (dest_value & (32'h0007_7fd5 | ef_id)) | 32'h0000_0002;
        end

        if (clear_rf)
            eflags[16] <= 1'b0;
        if (set_rf)
            eflags[16] <= 1'b1;
        // P2i Lab (imulfl, timing only, both cores, 2026-12-24): THE PRODUCT'S OVERFLOW LAST. It ends a way through the DSP block and a compare of 32 bits, and it had the
        // choices among the words, the older writes and POPF behind it: three gates, now one. The word writes no flags by its destination field. Check "P2I IMULFL".
        // +p2i_imulfl_break (simulation only, a broken version for it): OF is not written.
        if (exec && (aluop == ALUJMP_USTEP_IMUL_FLAGS)) begin
            eflags[0] <= muldiv_imul_overflow;
            if (!imulfl_break_sim) eflags[11] <= muldiv_imul_overflow;
        end
    end
end
// synthesis translate_off
// P2I IMULFL: CF and OF in the clock behind such a word, as the former statement (in the case of the words) wrote them
logic       p2i_ifl_on = 1'b0, p2i_ifl_v = 1'b0;
longint     p2i_ifl_n [0:1] = '{default: 0};
always @(posedge clk) begin
    p2i_ifl_on <= reset_n && exec && (aluop == ALUJMP_USTEP_IMUL_FLAGS);
    p2i_ifl_v  <= muldiv_imul_overflow;
    if (reset_n && exec && (aluop == ALUJMP_USTEP_IMUL_FLAGS)) begin
        p2i_ifl_n[muldiv_imul_overflow] <= p2i_ifl_n[muldiv_imul_overflow] + 1;
        if ((dest == DEST_FLAGS) || (dest == DEST_FLAGSL) || (dest == DEST_EFLAGS))
            $fatal(1, "P2I IMULFL MISMATCH: a word that takes the product's overflow writes the flags by its destination %02x", dest);
    end
    if (reset_n && p2i_ifl_on && ({eflags[11], eflags[0]} !== {2{p2i_ifl_v}}))
        $fatal(1, "P2I IMULFL MISMATCH: OF CF %b%b behind a product, before %b%b", eflags[11], eflags[0], p2i_ifl_v, p2i_ifl_v);
end
final $display("[data_unit] imulfl coverage: words that take the product's overflow: none %0d, one %0d", p2i_ifl_n[0], p2i_ifl_n[1]);
// synthesis translate_on

// An instruction can issue in its predecessor's last exec cycle, whose flag
// writes land at that edge. Take the backup again one cycle later.
logic flags_backup_refresh;

// A direct ALU load (ALU r, m) commits its flags at writeback, which can come
// after its successor has started and taken its backup. Count the direct
// loads issued before the executing instruction that have not written back;
// a flag commit from one of those is older, and its flags are merged into the
// backup (a fault in the successor must restore them, not the stale ones).
logic [1:0] loads_pending;          // issued, not yet written back
logic [1:0] older_loads_pending;    // of those, issued before the current instruction
logic       flag2_older_p;          // flag2 holds an older load's flag commit
always_ff @(posedge clk) begin
    if (!reset_n || load_pipe_flush) begin
        loads_pending <= 2'd0;
        older_loads_pending <= 2'd0;
        // P2i Lab (oldc): a fault of the next instruction in the clock in which a load commits its flags: the copy takes them all the same
        flag2_older_p <= reset_n && load_wb_alu_commit && (older_loads_pending != 2'd0) && !oldc_break_sim;
    end else begin
        loads_pending <= loads_pending + {1'b0, load_issue} -
                         {1'b0, load_wb_valid && (loads_pending != 2'd0)};
        flag2_older_p <= load_wb_alu_commit && (older_loads_pending != 2'd0);
        if (instr_start)
            older_loads_pending <= loads_pending -
                                   {1'b0, load_wb_valid && (loads_pending != 2'd0)};
        else if (load_wb_valid && (older_loads_pending != 2'd0))
            older_loads_pending <= older_loads_pending - 2'd1;
    end
end

// REPE/REPNE CMPS and SCAS commit every iteration (count, pointers and the
// compare's flags) and the microcode keeps no flags backup for them: a fault
// part way pushes the flags of the last completed iteration.
wire next_rep_flag_string = !next_instr.has_0f && next_instr.rep_lock[1] &&
                            ((next_instr.opcode == 8'hA6) || (next_instr.opcode == 8'hA7) ||
                             (next_instr.opcode == 8'hAE) || (next_instr.opcode == 8'hAF));

// P2i Lab (flbk, timing only, 2026-12-22): the copy's bits are taken by the clock behind the issue alone (flags_backup_refresh, a
// register): nothing reads them in between, and the issue had to reach their 32 enables across the core. Its valid bit is set by the
// issue as before. Check "P2I FLBK" against the copy taken by the issue too (p2i_fb_ref). +p2i_flbk_break (simulation only, a broken
// version for it): not taken there either.
logic flbk_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_flbk_break")) flbk_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (wrflg, 2026-12-22): an instruction that changes the flags and ends with its store (ADD / OR / ADC / SBB / AND / SUB / XOR
// [m], imm: words 039 03B 046) leaves in the clock in which the paging unit takes the write. When the page then refuses it, the
// successor has already taken the copy for itself, with the new flags, and the fault pushed those: an ADC or SBB on a read-only page
// (copy on write) was restarted with its own carry and gave a wrong result. The copy is kept with each write, beside its EIP and ESP
// (z486.sv wr_restart_eip), and put back when that write faults. A write in its instruction's first two clocks, or with an older
// load's flags still on their way, keeps none: such a store changes no flags, and its successor's copy is right.
// +p2i_wrflg_off (simulation only): as before.
logic       wrflg_off_sim = 1'b0;
logic [5:0] wr_flags_r;                                                          // OF SF ZF AF PF CF in front of the writing instruction
logic       wr_flags_v_r, wr_flags_back_r;
// synthesis translate_off
initial if ($test$plusargs("p2i_wrflg_off")) wrflg_off_sim = 1'b1;
longint     p2i_wf_n = 0, p2i_wf_d = 0;
always @(posedge clk) if (reset_n && wr_flags_back_r) begin
    p2i_wf_n <= p2i_wf_n + 1;
    if (!flags_backup_active || ({flags_backup[11], flags_backup[7:6], flags_backup[4], flags_backup[2], flags_backup[0]} != wr_flags_r)) p2i_wf_d <= p2i_wf_d + 1;
end
final $display("[data_unit] wrflg coverage: refused writes with a kept copy %0d, other flags than the copy then there %0d", p2i_wf_n, p2i_wf_d);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (wr_take) begin
        wr_flags_r   <= {flags_backup[11], flags_backup[7:6], flags_backup[4], flags_backup[2], flags_backup[0]};
        wr_flags_v_r <= flags_backup_active && !flags_backup_refresh && (older_loads_pending == 2'd0) && !flag2_older_p && !wrflg_off_sim;
    end
    if (!reset_n) wr_flags_v_r <= 1'b0;
    wr_flags_back_r <= reset_n && wr_fault && wr_flags_v_r;
end
// P2i Lab (tssflg, 2026-12-23): three words write the copy without FLGSBA, all of a task switch: 65F, and 788 and 789, which make it the new
// task's flags, with NT when the switch is a nested one, beside the new TMPeIP and TMPeSP (783, 785). The copy is valid since the start of
// the instruction, and was then kept: a fault behind these words (a segment or the LDT of the new task) and the T bit's #DB pushed the flags
// of the task that had been left, its VM and IOPL too, and an IRET without NT did not go back to the caller. The three words now write.
// +p2i_tssflg_off (simulation): as before.
logic tssflg_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_tssflg_off")) tssflg_off_sim = 1'b1;
// synthesis translate_on
wire  flbk_restore = exec && dest == DEST_EFLAGS && source_field == SRC_FLAGSB;
always_ff @(posedge clk) begin
    flags_backup_refresh <= reset_n && instr_start && !halted && !interrupt_entry;
    if (!reset_n) begin
        flags_backup_active <= 1'b0;
    end else if (wr_flags_back_r) begin                                          // P2i Lab (wrflg)
        flags_backup_active <= 1'b1;
    end else if (ifetch_page_fault) begin
        flags_backup_active <= 1'b1;
    end else if (interrupt_entry) begin
        flags_backup_active <= 1'b0;
    end else if (flbk_restore) begin
        // FAULT restores EFLAGS from the backup (892, ABC), which consumes it: the
        // interrupt entry's EFLAGS -> FLAGSB then takes the RF the fault set.
        flags_backup_active <= 1'b0;
    end else if (instr_start && !halted) begin
        flags_backup_active <= !next_rep_flag_string;
    end else if (!flags_backup_refresh && !(flag2_older_p && flags_backup_active) && exec && aluop == ALUJMP_FLGSBA) begin
        flags_backup_active <= 1'b1;
    end
end
always_ff @(posedge clk) begin
    if (!reset_n)
        flags_backup <= 32'd0;
    else if (wr_flags_back_r)                                                    // P2i Lab (wrflg)
        {flags_backup[11], flags_backup[7:6], flags_backup[4], flags_backup[2], flags_backup[0]} <= wr_flags_r;
    else if (ifetch_page_fault)
        flags_backup <= eflags;
    else if (interrupt_entry || flbk_restore)
        ;
    else if (flags_backup_refresh && !flbk_break_sim)
        flags_backup <= eflags_fwd;
    else if (flag2_older_p && flags_backup_active) begin
        flags_backup[0]  <= flag2_cf_r;
        flags_backup[4]  <= flag2_af_r;
        flags_backup[11] <= flag2_of_r;
        if (flag2_zsp_r) begin
            flags_backup[2] <= flag2_pf;
            flags_backup[6] <= flag2_zf;
            flags_backup[7] <= flag2_sf;
        end
    end else if (exec && aluop == ALUJMP_FLGSBA) begin
        if (!flags_backup_active) flags_backup <= eflags;
    end else if (exec && dest == DEST_FLAGSB) begin
        if (!flags_backup_active || !tssflg_off_sim) flags_backup <= dest_value;                 // (tssflg)
    end
end
// synthesis translate_off
logic [31:0] p2i_fb_ref = 32'd0;
longint      p2i_fb_n = 0, p2i_fb_r = 0;
always @(posedge clk) begin
    if (!reset_n) p2i_fb_ref <= 32'd0;
    else if (wr_flags_back_r) {p2i_fb_ref[11], p2i_fb_ref[7:6], p2i_fb_ref[4], p2i_fb_ref[2], p2i_fb_ref[0]} <= wr_flags_r;
    else if (ifetch_page_fault) p2i_fb_ref <= eflags;
    else if (interrupt_entry || flbk_restore) ;
    else if ((instr_start && !halted) || flags_backup_refresh) p2i_fb_ref <= eflags_fwd;
    else if (flag2_older_p && flags_backup_active) begin
        p2i_fb_ref[0]  <= flag2_cf_r;
        p2i_fb_ref[4]  <= flag2_af_r;
        p2i_fb_ref[11] <= flag2_of_r;
        if (flag2_zsp_r) begin
            p2i_fb_ref[2] <= flag2_pf;
            p2i_fb_ref[6] <= flag2_zf;
            p2i_fb_ref[7] <= flag2_sf;
        end
    end else if (exec && aluop == ALUJMP_FLGSBA) begin
        if (!flags_backup_active) p2i_fb_ref <= eflags;
    end else if (exec && dest == DEST_FLAGSB) begin
        if (!flags_backup_active || !tssflg_off_sim) p2i_fb_ref <= dest_value;
    end
    if (reset_n && ((flags_backup_active && !flags_backup_refresh) || (exec && (source_field == SRC_FLAGSB))) &&
        (flags_backup !== p2i_fb_ref))
        $fatal(1, "P2I FLBK MISMATCH: the flags' copy %08x, before %08x (a word reads it: %b)", flags_backup, p2i_fb_ref,
               exec && (source_field == SRC_FLAGSB));
    if (reset_n && flags_backup_refresh) p2i_fb_n <= p2i_fb_n + 1;
    if (reset_n && exec && (source_field == SRC_FLAGSB)) p2i_fb_r <= p2i_fb_r + 1;
end
final $display("[data_unit] flbk coverage: copies %0d, words that read one %0d", p2i_fb_n, p2i_fb_r);
// synthesis translate_on

//=============================================================================
// Arithmetic engines
//=============================================================================

// Direct register-memory ALU operations execute after the registered VIPT
// result boundary.  Keep their seven-operation add/logic datapath separate
// from the microcode ALU: sharing it creates a combinational loop through the
// WB-to-successor GPR bypass, and qualifying computation with fault state drags
// the divide-overflow cone onto every load result.  Faults gate commit below;
// they need not gate this side-effect-free calculation.
assign load_wb_alu_exec = load_wb_valid && load_wb_is_alu;
assign load_wb_alu_commit = load_wb_alu_exec && !older_cancel;                // (oldc)

wire [31:0] load_wb_alu_dst = (load_wb_size == 2'd0)
    ? (load_wb_dst[2] ? {24'd0, load_wb_dst_base_r[15:8]}
                      : {24'd0, load_wb_dst_base_r[7:0]})
    : (load_wb_size == 2'd1) ? {16'd0, load_wb_dst_base_r[15:0]}
                             : load_wb_dst_base_r;
logic [31:0] load_wb_add_a;
logic [31:0] load_wb_add_b;
logic        load_wb_add_cin;
logic        load_wb_arith;
logic        load_wb_sub;
logic [31:0] load_wb_logic_result;

always_comb begin
    load_wb_add_a = load_wb_alu_dst;
    load_wb_add_b = load_wb_data;
    load_wb_add_cin = 1'b0;
    load_wb_arith = 1'b0;
    load_wb_sub = 1'b0;
    load_wb_logic_result = load_wb_alu_dst;

    case (load_wb_alu_op)
        ALU_ADD: load_wb_arith = 1'b1;
        ALU_ADC: begin
            load_wb_arith = 1'b1;
            load_wb_add_cin = eflags_fwd[0];
        end
        ALU_SUBT: begin
            load_wb_arith = 1'b1;
            load_wb_sub = 1'b1;
            // P2i Lab (cmpd): CMP [m],r and CMP [m],imm subtract the other operand from memory
            load_wb_add_a = load_wb_rev ? load_wb_data : load_wb_alu_dst;
            load_wb_add_b = load_wb_rev ? ~load_wb_alu_dst : ~load_wb_data;
            load_wb_add_cin = 1'b1;
        end
        ALU_SBB: begin
            load_wb_arith = 1'b1;
            load_wb_sub = 1'b1;
            load_wb_add_b = ~load_wb_data;
            load_wb_add_cin = ~eflags_fwd[0];
        end
        ALU_AND: load_wb_logic_result = load_wb_alu_dst & load_wb_data;
        ALU_OR:  load_wb_logic_result = load_wb_alu_dst | load_wb_data;
        ALU_XOR: load_wb_logic_result = load_wb_alu_dst ^ load_wb_data;
        default: ;
    endcase
end

wire [32:0] load_wb_sum33 = {1'b0, load_wb_add_a} +
                            {1'b0, load_wb_add_b} +
                            {32'd0, load_wb_add_cin};
wire [8:0] load_wb_sum8 = {1'b0, load_wb_add_a[7:0]} +
                          {1'b0, load_wb_add_b[7:0]} +
                          {8'd0, load_wb_add_cin};
wire [16:0] load_wb_sum16 = {1'b0, load_wb_add_a[15:0]} +
                            {1'b0, load_wb_add_b[15:0]} +
                            {16'd0, load_wb_add_cin};
assign load_wb_alu_result = load_wb_arith ? load_wb_sum33[31:0]
                                          : load_wb_logic_result;

wire load_wb_result_sign = load_wb_size == 2'd0
                         ? load_wb_alu_result[7]
                         : load_wb_size == 2'd1
                         ? load_wb_alu_result[15] : load_wb_alu_result[31];
wire load_wb_dst_sign = load_wb_size == 2'd0
                      ? load_wb_alu_dst[7]
                      : load_wb_size == 2'd1
                      ? load_wb_alu_dst[15] : load_wb_alu_dst[31];
wire load_wb_src_sign = load_wb_size == 2'd0
                      ? load_wb_data[7]
                      : load_wb_size == 2'd1
                      ? load_wb_data[15] : load_wb_data[31];
wire load_wb_carry = load_wb_size == 2'd0 ? load_wb_sum8[8] :
                     load_wb_size == 2'd1 ? load_wb_sum16[16] :
                                            load_wb_sum33[32];
// P2i Lab (cmpd): a subtraction overflows when the operands' signs differ and the result's differs
// from the minuend's, the memory operand's for CMP [m],r / [m],imm (load_wb_rev).
wire load_wb_overflow = load_wb_arith &&
    (load_wb_sub
        ? ((load_wb_dst_sign ^ load_wb_src_sign) &
           ((load_wb_rev ? load_wb_src_sign : load_wb_dst_sign) ^ load_wb_result_sign))
        : (~(load_wb_dst_sign ^ load_wb_src_sign) &
           (load_wb_dst_sign ^ load_wb_result_sign)));
wire load_wb_aux_carry = load_wb_arith &&
    (load_wb_alu_dst[4] ^ load_wb_data[4] ^ load_wb_alu_result[4]);
wire load_wb_zero = load_wb_size == 2'd0
                  ? load_wb_alu_result[7:0] == 8'd0
                  : load_wb_size == 2'd1
                  ? load_wb_alu_result[15:0] == 16'd0
                  : load_wb_alu_result == 32'd0;
wire load_wb_parity = ~^load_wb_alu_result[7:0];

always_comb begin
    load_wb_alu_flags = eflags_fwd;
    load_wb_alu_flags[11] = load_wb_overflow;
    load_wb_alu_flags[7] = load_wb_result_sign;
    load_wb_alu_flags[6] = load_wb_zero;
    load_wb_alu_flags[4] = load_wb_aux_carry;
    load_wb_alu_flags[2] = load_wb_parity;
    load_wb_alu_flags[0] = load_wb_kcf ? eflags_fwd[0] : load_wb_arith                   // (rmw1)
                         ? (load_wb_sub ? ~load_wb_carry : load_wb_carry)
                         : 1'b0;
end

assign load_wb_st_data = load_wb_alu_result;                                             // P2i Lab (rmw1)
assign load_wb_commit_data = load_wb_is_alu ? load_wb_alu_result
                                            : load_wb_data;

// P2i Lab (shcap, timing only, 2026-12-23): the operands of a word that shifts are chosen while it stands at the microcode ROM's port A, a clock
// before it runs, and go into two registers beside the barrel (shifter.sv, "shcap"): its source (TMPB to TMPE, COUNTR, the immediate, all ones,
// SRCREG with what is written on this edge, or a SHIFT1's result) and its ALU operand (TMPB to TMPD, the immediate, a constant). What the word in
// EX writes into one of them comes past the register: no other way than dest_value leads there right in front of a word that shifts. They are
// loaded in every clock in which such a word stands there, without the stall and without the ROM's enable: the last load counts, the one of the
// clock in which the ROM moves, and no word that shifts waits in EX while another one stands at the port (both from the microcode, and checked:
// "P2I SHCAP" here and in shifter.sv). +p2i_shcap_break=N (simulation only, broken versions for them): 1, the word in EX is not looked at;
// 2, TMPE is lost; 3, SIGMA is not taken; 4, COUNTR is lost; 5, FFFF0000h loses its bits 19-16.
logic [2:0] shcap_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_shcap_break=%d", shcap_break_sim)) shcap_break_sim = 3'd0;
// synthesis translate_on
// P2i Lab (regop, timing only, 2026-12-24): THE REGISTERS THAT SUCH A WORD NAMES ARE TAKEN THE SAME WAY. DSTREG (the ALU operand of every SHIFT2, both
// operands of BT .. BTC's four bit tests) and SRCREG as the ALU operand (two words) were read in the word's own clock, forwarding included, behind
// three gates of enables: the slowest paths to SIGMA, the held shift and its flags. sc_dst, DSTREG at the operand's size with every load that is
// forwarded to it, is taken a clock before: the word in front is the instruction's SHIFT1 or LDBS*, which writes no register, and the issue rules
// keep an older instruction's late write off the register from the first word on (a SHIFT1 reads it itself). Check "P2I REGOP" (shifter.sv): the
// register as the word reads it, in every word that shifts. A one-word shift reads its register itself (shfold). +p2i_regop_break=N (simulation
// only, broken versions for it): 1, the load in front is not looked at; 2, a bit test's source is lost; 3, SRCREG takes DSTREG's value.
logic [1:0] regop_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_regop_break=%d", regop_break_sim)) regop_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] sc_dst = (regop_break_sim == 2'd1) ? shvw_format(rg_dst_lo, rg_dst_hi, dst_reg_sel_r[2], op_size_sh)
                                                               : shvw_format(shvw_dst_lo, shvw_dst_hi, dst_reg_sel_r[2], op_size_sh);
wire  [5:0] sc_al = shift_next_a[18:13];
wire  [5:0] sc_sr = shift_next_a[12:7];
wire  [6:0] sc_op = shift_next_a[6:0];
wire        sc_en = (sc_op == ALUJMP_SHIFT) || (sc_op == ALUJMP_SHIFT2) || (sc_op == ALUJMP_BITTST) || (sc_op == ALUJMP_USTEP_AAD_SHIFT);
wire  [3:0] sc_fw = {4{shift_exec_ns && (shcap_break_sim != 3'd1)}} &                                 // written in this clock (if nothing stalls)
                    {dest == DEST_TMPE, dest == DEST_TMPD, dest == DEST_TMPC, dest == DEST_TMPB};
wire  [3:0] sc_st = {(sc_sr == SRC_TMPE) && (shcap_break_sim != 3'd2), sc_sr == SRC_TMPD, sc_sr == SRC_TMPC, sc_sr == SRC_TMPB};
wire  [2:0] sc_at = {sc_al == ALUSRC_TMPD, sc_al == ALUSRC_TMPC, sc_al == ALUSRC_TMPB};
`Z486_KEEP_NODE wire sc_sf = |(sc_st & sc_fw);
`Z486_KEEP_NODE wire sc_af = |(sc_at & sc_fw[2:0]);
`Z486_KEEP_NODE wire [3:0] sc_s = sc_st & ~sc_fw;
`Z486_KEEP_NODE wire [2:0] sc_a = sc_at & ~sc_fw[2:0];
wire        sc_s2 = (sc_op == ALUJMP_SHIFT2) && (sc_sr == SRC_SIGMA);                                 // (its word before is always a SHIFT1)
wire        sc_sg = (sc_op != ALUJMP_SHIFT2) && (sc_sr == SRC_SIGMA) && (shcap_break_sim != 3'd3);
`Z486_KEEP_NODE wire [31:0] sc_s1 = ({32{sc_sr == SRC_SRCREG}} & cap_src_value) | ({32{sc_s[0]}} & tmpb) | ({32{sc_s[1]}} & tmpc);
`Z486_KEEP_NODE wire [31:0] sc_s0 = ({32{(sc_sr == SRC_COUNTR) && (shcap_break_sim != 3'd4)}} & countr) |
                                    ({32{sc_sr == SRC_IMM}} & instr.immediate) | ({32{(sc_sr == SRC_DSTREG) && (regop_break_sim != 2'd2)}} & sc_dst);   // (regop)
`Z486_KEEP_NODE wire [31:0] sc_s3 = ({32{sc_s[2]}} & tmpd) | ({32{sc_s[3]}} & tmpe) | sc_s0 | {32{sc_sr == SRC_NEG1}};
wire [31:0] sc_src = ({32{sc_sf}} & dest_value) | ({32{sc_s2}} & shift_setup_result) | sc_s1 | sc_s3;
wire        sc_m16 = (sc_al == ALUSRC_MASK16);
wire        sc_m9  = (sc_al == ALUSRC_CONST_1FF) || sc_m16;
wire        sc_m3  = (sc_al == ALUSRC_CONST_7) || sc_m9;
wire        sc_m2  = (sc_al == ALUSRC_CONST_3) || sc_m3;
wire        sc_hi  = (sc_al == ALUSRC_CONST_FFFF0000);
wire [31:0] sc_const = {{12{sc_hi}}, {4{(sc_al == ALUSRC_CONST_F0000) || (sc_hi && (shcap_break_sim != 3'd5))}}, sc_m16,
                        (sc_al == ALUSRC_CONST_4000) || sc_m16, {5{sc_m16}}, {6{sc_m9}}, sc_m3, sc_m2, (sc_al == ALUSRC_CONST_1) || sc_m2};
`Z486_KEEP_NODE wire [31:0] sc_a1 = ({32{sc_a[0]}} & tmpb) | ({32{sc_a[1]}} & tmpc) | ({32{sc_a[2]}} & tmpd);
`Z486_KEEP_NODE wire [31:0] sc_a2 = ({32{sc_al == ALUSRC_DSTREG}} & sc_dst) | ({32{sc_al == ALUSRC_IMM}} & instr.immediate) |                   // (regop)
                                    ({32{sc_al == ALUSRC_SRCREG}} & ((regop_break_sim == 2'd3) ? sc_dst : cap_src_value));
wire [31:0] sc_alu = ({32{sc_af}} & dest_value) | sc_const | sc_a1 | sc_a2;
// (the source's class as z486.sv decodes it, for the checks here and there; shift2_next_sel_b is 0: sh2a)
wire [1:0] shift2_next_source = shift2_next_sel_b ? shift2_next_source_b
                                                  : shift2_next_source_a;
// synthesis translate_off
wire p2i_sc_q = (aluop == ALUJMP_SHIFT) || (aluop == ALUJMP_SHIFT2) || (aluop == ALUJMP_BITTST) || (aluop == ALUJMP_USTEP_AAD_SHIFT);
int  p2i_sc_n [0:3];
initial for (int k = 0; k < 4; k++) p2i_sc_n[k] = 0;
always @(posedge clk) if (reset_n && sc_en) begin
    if (shift_exec_ns && p2i_sc_q)
        $fatal(1, "P2I SHCAP MISMATCH: a word that shifts (%02x) stands in EX while another one (%02x, source %02x) stands at the ROM's port",
               aluop, sc_op, sc_sr);
    if (exec && (fmv_tmpb || fmv_tmpc || scd_ok || scd_hit || gate_detect || muldiv_tmpb_write || ldf_commit || (aluop == ALUJMP_FMUL_LD)) &&
        shift2_capture_ce && !instr_start)
        $fatal(1, "P2I SHCAP MISMATCH: a temporary written past dest_value (word %02x) in front of a word that shifts (%02x)", aluop, sc_op);
    if (shift2_capture_ce && exec && sc_sf) p2i_sc_n[0] <= p2i_sc_n[0] + 1;
    if (shift2_capture_ce && exec && sc_af) p2i_sc_n[1] <= p2i_sc_n[1] + 1;
    if (shift2_capture_ce && exec && sc_s2) p2i_sc_n[2] <= p2i_sc_n[2] + 1;
    if (!shift2_capture_ce) p2i_sc_n[3] <= p2i_sc_n[3] + 1;
end
final $display("[data_unit] shcap coverage: operands taken from the word in EX: source %0d, ALU operand %0d, a SHIFT1's result %0d; clocks in which such a word waited at the port %0d",
               p2i_sc_n[0], p2i_sc_n[1], p2i_sc_n[2], p2i_sc_n[3]);
// synthesis translate_on

// synthesis translate_off
// P2i Lab (alufast): alu_alt takes the decimal and ASCII adjusts' decisions from SIGMA, the operand
// that the two words holding these operations (189, 18D) read. Checked in every execution.
logic [1:0] alufast_break_sim;
initial if (!$value$plusargs("p2i_alufast_break=%d", alufast_break_sim)) alufast_break_sim = 2'd0;
longint p2i_aluadj_n = 0;
always @(posedge clk)
    if (reset_n && exec && ((alu_operation == ALU_DAA) || (alu_operation == ALU_DAS) ||
                            (alu_operation == ALU_AAA) || (alu_operation == ALU_AAS))) begin
        p2i_aluadj_n <= p2i_aluadj_n + 1;
        if (alu_dst[7:0] !== ((alufast_break_sim == 2'd1) ? tmpb[7:0] : sigma[7:0]))
            $fatal(1, "P2I ALUADJ MISMATCH: op %02x operand %08x sigma %08x", alu_operation, alu_dst, sigma);
    end
final if (p2i_aluadj_n != 0) $display("[data_unit] alufast coverage: %0d adjusts", p2i_aluadj_n);
// synthesis translate_on
`ifndef Z486_USE_ALTERA_ALU
assign alu_p_sum   = 32'd0;                     // (sigsum: alu.sv gives its result in one piece)
assign alu_p_other = alu_result;
assign alu_p_fill  = 1'b0;
assign alu_k_fill  = 2'b00;
assign alu_s_sum   = 4'd0;
assign alu_s_other = 4'b1111;
assign alu_s_fill  = 4'd0;
`endif
`ifdef Z486_USE_ALTERA_ALU
alu_alt alu_inst (
    .adj(sigma[7:0]),
    .part_sum(alu_p_sum),                       // P2i Lab (sigsum)
    .part_other(alu_p_other),
    .part_fill(alu_p_fill),
    .part_fill_k(alu_k_fill),                   // P2i Lab (sgrest)
    .sel_sum(alu_s_sum),
    .sel_other(alu_s_other),
    .sel_fill(alu_s_fill),
`else
alu alu_inst (
`endif
    .op(alu_operation),
    .src(alu_src),
    .dst(alu_dst),
    .op_size(op_size),
    .flags(eflags_fwd),
    .update_carry(update_carry),
    .result(alu_result),
    .flags_out(alu_flags),
    .zsp_update(alu_zsp_update)
);

// P2i Lab (timing study 8, shvw): the shifter's two forwarded GPR reads from the per-register EX
// views. A view is the register with the plain-load write-back and the ROM-load merge applied by
// its own mask bits, so no indexed mask select stands in front of the data: the two 4:1 halves
// (registers 0-3 and 4-7) are selected by the register's bits 1:0 (flops), and one LUT per bit
// takes the half by bit 2 and formats to the size (a byte is AL..BL or AH..BH: both in the low
// half, bit 2 picks bits 15:8). read_gpr_load_forwarded(r, s) = format(s, gpr_ex_view[s == 0 ?
// {0, r[1:0]} : r]), which is this. Checked below ("P2I SHVW MISMATCH").
// (rshare: shvw_dst_lo .. shvw_src_hi and shvw_format stand above, beside the views: every operand tree reads them.)
wire [31:0] shvw_dst = shvw_format(shvw_dst_lo, shvw_dst_hi, dst_reg_sel_r[2], shift_data_size);
wire [31:0] shvw_src = shvw_format(shvw_src_lo, shvw_src_hi, src_reg_sel_r[2], shift_data_size);
// synthesis translate_off
// (a shift of the one-byte opcodes has no source register: its /digit stands there, and may name the register of a routine's load)
`ifdef P2I_CORE_FAST
localparam P2I_SHVW_SRC1 = 1'b1;
`else
localparam P2I_SHVW_SRC1 = 1'b0;                        // (the 486 core reads neither register beside such a load: every word is compared)
`endif
`ifdef P2I_CORE_FAST
// (oprsh) the words that take the shifter's halves: those that use its result or its state, and BSWAP
wire    p2i_shvw_use = exec && ((shift_sigma_sel != 2'd0) || shift_is_shift2 || (aluop == ALUJMP_SHIFT1) || (dest == DEST_USTEP_BSWAP) ||
                                (aluop == ALUJMP_BITTST));
longint p2i_oprsh_n = 0;
always @(posedge clk) if (reset_n && exec && (pend_mem_mask_r[dst_reg_sel_r] || pend_mem_mask_r[src_reg_sel_r])) p2i_oprsh_n <= p2i_oprsh_n + 1;
final $display("[data_unit] oprsh coverage: words beside the data of a routine's load to one of their registers %0d", p2i_oprsh_n);
`else
wire    p2i_shvw_use = 1'b1;
`endif
// (2026-12-24) The first word of SHLD and SHRD (SHIFT1: 0FC, 102) reads its target and the count only; the source stands in it for the word behind, which takes
// the captured one (shcap). Beside the data of a routine's load to that source (POP BP, then SHLD EAX,EBP,20) the view was still the old register, unread.
wire    p2i_shvw_sh1 = (aluop == ALUJMP_SHIFT1) && (alu_source != ALUSRC_SRCREG) && (source_live != SRC_SRCREG);
longint p2i_shvw_n = 0, p2i_shvw_byte_hi = 0;
always @(posedge clk)
    if (reset_n) begin
        if (p2i_shvw_use &&
            ((shvw_dst !== read_gpr_load_forwarded(dst_reg_sel_r, shift_data_size)) ||
             ((shvw_src !== read_gpr_load_forwarded(src_reg_sel_r, shift_data_size)) && (instr.has_0f || !P2I_SHVW_SRC1) && !p2i_shvw_sh1)))
            $fatal(1, "P2I SHVW MISMATCH: dst r%0d %08x old %08x, src r%0d %08x old %08x, size %0d",
                   dst_reg_sel_r, shvw_dst, read_gpr_load_forwarded(dst_reg_sel_r, shift_data_size),
                   src_reg_sel_r, shvw_src, read_gpr_load_forwarded(src_reg_sel_r, shift_data_size),
                   shift_data_size);
        if (shift_exec) begin
            p2i_shvw_n <= p2i_shvw_n + 1;
            if ((shift_data_size == 2'd0) && (dst_reg_sel_r[2] || src_reg_sel_r[2]))
                p2i_shvw_byte_hi <= p2i_shvw_byte_hi + 1;
        end
    end
final $display("[data_unit] shvw coverage: %0d shift words, %0d with a byte read of AH..BH selected",
               p2i_shvw_n, p2i_shvw_byte_hi);
// synthesis translate_on
// synthesis translate_off
// P2i Lab (rshare): the shared reads and the merges after the selection equal the former reads, on every cycle.
longint p2i_rs_shift_n = 0, p2i_rs_dly_n = 0, p2i_rs_base_n = 0;
always @(posedge clk)
    if (reset_n) begin
        if ((opr_put(rs_alu_dst, rl_alu_dst) !== read_gpr_load_forwarded(dst_reg_sel_r, op_size_rd)) ||          // (oprlast)
            (opr_put(rs_alu_src, rl_alu_src) !== read_gpr_load_forwarded(src_reg_sel_r, op_size_rd)) ||
            (opr_put(rs_src_dst, rl_src_dst) !== read_gpr_load_forwarded(dst_reg_sel_r, srcreg_size_src)) ||
            (opr_put(rs_src_src, rl_src_src) !== read_gpr_load_forwarded(src_reg_sel_r, op_size_src)) ||
            (rs_op_src  !== read_gpr_load_forwarded(src_reg_sel_r, op_size)))
            $fatal(1, "P2I RSHARE MISMATCH: dst r%0d src r%0d sizes %0d %0d %0d %0d", dst_reg_sel_r, src_reg_sel_r,
                   op_size_rd, srcreg_size_src, op_size_src, op_size);
        if (cap_src_value !== read_gpr_capture(src_reg_sel_r, op_size))
            $fatal(1, "P2I RSHARE MISMATCH: captured r%0d size %0d %08x, old %08x", src_reg_sel_r, op_size,
                   cap_src_value, read_gpr_capture(src_reg_sel_r, op_size));
        if (load_capture_base !== gpr_capture_view[load_capture_widx])
            $fatal(1, "P2I RSHARE MISMATCH: load base r%0d %08x, old %08x", load_capture_widx, load_capture_base,
                   gpr_capture_view[load_capture_widx]);
        if (shift2_capture_ce && shift2_next_valid && (shift2_next_source == 2'd3)) begin
            if (pend_shift_mask[cap_src_idx]) p2i_rs_shift_n <= p2i_rs_shift_n + 1;
            if (pend_dly_mask[cap_src_idx]) p2i_rs_dly_n <= p2i_rs_dly_n + 1;
        end
        if (load_alu_dst_capture && (pend_shift_mask[load_capture_widx] || pend_dly_mask[load_capture_widx]))
            p2i_rs_base_n <= p2i_rs_base_n + 1;
    end
// P2i Lab (oprlast): the sources that changed, against the former reads
function automatic logic [31:0] p2i_ol_src(input logic [5:0] field);
    case (field)
        SRC_EAX: p2i_ol_src = read_gpr_load_forwarded(3'd0, 2'd2);
        SRC_ECX, SRC_eCX: p2i_ol_src = read_gpr_load_forwarded(3'd1, 2'd2);
        SRC_EDX: p2i_ol_src = read_gpr_load_forwarded(3'd2, 2'd2);
        SRC_ESP: p2i_ol_src = read_gpr_load_forwarded(3'd4, 2'd2);
        SRC_EBP: p2i_ol_src = read_gpr_load_forwarded(3'd5, 2'd2);
        SRC_ESI: p2i_ol_src = read_gpr_load_forwarded(3'd6, 2'd2);
        SRC_EDI: p2i_ol_src = read_gpr_load_forwarded(3'd7, 2'd2);
        SRC_eAX_AL: p2i_ol_src = read_gpr_load_forwarded(3'd0, op_size_src);
        SRC_eDX_AH: p2i_ol_src = read_gpr_load_forwarded(op_size_src == 2'd0 ? 3'd4 : 3'd2, op_size_src);
        SRC_IRF: p2i_ol_src = read_gpr_load_forwarded(countr[2:0], op_size_src == 2'd2 ? 2'd2 : 2'd1);
        SRC_OPR_R: p2i_ol_src = opr_r;
        SRC_DSTREG: p2i_ol_src = read_gpr_load_forwarded(dst_reg_sel_r, srcreg_size_src);
        SRC_SRCREG: p2i_ol_src = read_gpr_load_forwarded(src_reg_sel_r, op_size_src);
        default: p2i_ol_src = source_value_live;        // not changed
    endcase
endfunction
function automatic logic [31:0] p2i_ol_alu(input logic [5:0] field);
    case (field)
        ALUSRC_OPR_R: p2i_ol_alu = opr_r;
        ALUSRC_DSTREG: p2i_ol_alu = read_gpr_load_forwarded(dst_reg_sel_r, op_size_rd);
        ALUSRC_SRCREG: p2i_ol_alu = read_gpr_load_forwarded(src_reg_sel_r, op_size_rd);
        default: p2i_ol_alu = (field[5:3] == 3'd0) ? read_gpr_load_forwarded(field[2:0], 2'd2) : alu_source_value_live;
    endcase
endfunction
longint p2i_ol_n [0:5] = '{default: 0};
always @(posedge clk)
    if (reset_n) begin
        // (irfix: the register that COUNTR names, in the clock in which its word runs; a fault keeps the word that ran, with COUNTR moved on)
        if (((source_value_live !== p2i_ol_src(source_live)) && ((source_live != SRC_IRF) || exec)) || (alu_source_value_live !== p2i_ol_alu(alu_source_live)) ||
            ((source_live == SRC_IRF) && exec && (p2i_wrw_old !== p2i_ol_src(SRC_IRF))) ||
            (p2i_shvw_use &&
             ((shvw_dst !== shvw_format(gpr_ex_view[{1'b0, dst_reg_sel_r[1:0]}], gpr_ex_view[{1'b1, dst_reg_sel_r[1:0]}], dst_reg_sel_r[2],
                                        shift_data_size)) ||
              ((shvw_src !== shvw_format(gpr_ex_view[{1'b0, src_reg_sel_r[1:0]}], gpr_ex_view[{1'b1, src_reg_sel_r[1:0]}], src_reg_sel_r[2],
                                         shift_data_size)) && (instr.has_0f || !P2I_SHVW_SRC1) && !p2i_shvw_sh1))))
            $fatal(1, "P2I OPRLAST MISMATCH: source %02x %08x (%08x), ALU source %02x %08x (%08x), pending %b mode %0d OPR_R %08x",
                   source_live, source_value_live, p2i_ol_src(source_live), alu_source_live, alu_source_value_live,
                   p2i_ol_alu(alu_source_live), pend_mem_mask_r, recipe_memory_mode, opr_r);
        if (exec) begin
            if ((source_live != SRC_OPR_R) && (src_lanes != 5'd0)) p2i_ol_n[0] <= p2i_ol_n[0] + 1;
            if ((alu_source_live != ALUSRC_OPR_R) && (alu_lanes != 5'd0)) p2i_ol_n[1] <= p2i_ol_n[1] + 1;
            if (src_lanes[1] || alu_lanes[1]) p2i_ol_n[2] <= p2i_ol_n[2] + 1;
            if (src_lanes[2] || alu_lanes[2]) p2i_ol_n[3] <= p2i_ol_n[3] + 1;
            if (af_is && (alu_lanes != 5'd0)) p2i_ol_n[4] <= p2i_ol_n[4] + 1;
            if ((source_live != SRC_OPR_R) && (source_live != SRC_DSTREG) && (source_live != SRC_SRCREG) && (src_lanes != 5'd0))
                p2i_ol_n[5] <= p2i_ol_n[5] + 1;
        end
    end
final $display("[data_unit] oprlast coverage: a load's data in the source %0d, in the ALU source %0d (AH..BH read behind a wider load %0d, a load into AH..BH %0d; the microcode's own registers %0d and %0d)",
               p2i_ol_n[0], p2i_ol_n[1], p2i_ol_n[2], p2i_ol_n[3], p2i_ol_n[5], p2i_ol_n[4]);
final $display("[data_unit] rshare coverage: captured shift operands with a deferred shift landing %0d, a delay-slot write %0d; load bases with a write landing %0d",
               p2i_rs_shift_n, p2i_rs_dly_n, p2i_rs_base_n);
// synthesis translate_on
`ifdef P2I_CORE_FAST
// synthesis translate_off
// P2i Lab (sh1c, the Fast core, 2026-12-05): a one-word shift reads its register in its only word
// through the EX view (shvw_dst), where the two-word recipe's SHIFT2 read it a clock later. The
// issue rules (hardwired_control.sv: shift_confN and loaduse_conflict at an RNI edge,
// pbn_shift_conf for the B1 slot) keep the writes landing on this edge (a deferred shift commit, a
// delay-slot write: read_gpr_capture's view) off that register ("P2I SH1C MISMATCH (dst)").
always @(posedge clk)
    if (reset_n && shift_exec && sh1c_fw && shift_is_shift2 &&
        (shvw_dst !== read_gpr_capture(dst_reg_sel_r, shift_data_size)))
        $fatal(1, "P2I SH1C MISMATCH (dst): r%0d size %0d read %08x, with the writes landing on this edge %08x",
               dst_reg_sel_r, shift_data_size, shvw_dst,
               read_gpr_capture(dst_reg_sel_r, shift_data_size));
// synthesis translate_on
`endif

`ifdef P2I_CORE_FAST
// P2i Lab (fmul, the Fast core, 2026-12-05): a fast IMUL r,r/m(,imm) (0F AF, 69, 6B) sets CF in its
// RNI delay slot (USTEP_IMUL_FLAGS), the successor's instr_start, where the shifter captures the
// carry of RCL / RCR (instr_cf) from the flags before that edge's write: it takes the product's CF
// there, as uc_flags does (flags_backup takes it on the next edge, flags_backup_refresh). In the
// other USTEP_IMUL_FLAGS words (F6 / F7's RNI word, the 386 routine's 1B6) the same value, unused
// (no instr_start). +p2i_fmul_race drops it with the other slot copies.
wire shift_carry_in = (exec && (aluop == ALUJMP_USTEP_IMUL_FLAGS) && !fmul_race_sim) ?
                      muldiv_imul_overflow : eflags_fwd[0];
`else
wire shift_carry_in = eflags_fwd[0];
`endif

shifter shifter_inst (
    .clk(clk),
    .reset_n(reset_n),
    .exec(shift_exec),
    .exec_ns(shift_exec_ns),            // P2i Lab (shplain)
    .aluop(aluop),
    .shift_aluop(shift_aluop),
    .source_field(source_field),
    .source_class(shift_source_class),
    .shift2_source(shift2_source),
    .is_shift2(shift_is_shift2),
    .captured(shift_captured),
    .pre_terms(shift_pre),
    .capture_en(sc_en),                 // P2i Lab (shcap)
    .capture_src(sc_src),
    .capture_sig(sc_sg),
    .capture_alu(sc_alu),
    .alu_source(alu_source),
    .instr_start(instr_start),
    .instr_is_shxd_next(next_instr.shift_is_double),
`ifdef P2I_CORE_FAST
    .sh1c_load(instr_start && next_instr.sh1w),     // P2i Lab (sh1c): a one-word shift's SHIFT1 state
    .sh1c_raw_next(next_instr.opcode[4] ? 5'd1 : next_instr.immediate[4:0]),
    .sh1c_op_next(next_instr.shift_operation),
    .sh1c_size_next(next_instr.operand_size),
    .sh1c_fw(sh1c_fw),
    .sh1c_np(sh1c_np),                  // P2i Lab (shplain)
    .sh1c_rt(sh1c_rt),
    .sh1c_sg(sh1c_sg),
    .shp_np(shp_np),                    // P2i Lab (shfold)
    .shp_en(shp_en),
    .reg_lo(rg_dst_lo),
    .reg_hi(rg_dst_hi),
    .ld_v(load_wb_fwd_vc[2]),
    .ld_lo(ldq_sh_lo),
    .ld_hi(ldq_sh_hi && (shreg_break_sim != 2'd3)),
    .ld_data(load_wb_forward_data),
`endif
    .carry_in(shift_carry_in),
    .shift_right(instr.shift_right),
    .shift_operation(instr.shift_operation),
    .op_size(op_size_sh),               // P2i Lab: op_size's copy for the shifter
    .op_size_c(op_size_sc),             // P2i Lab (shpre)
    .sigma_lo(sigma_lo),
    .alu_dst(sh_dst),                   // P2i Lab (shset)
    .alu_src(alu_src),
    .gpr_src_op_size(rs_op_src),         // P2i Lab (rshare)
    .gpr_dst_shift_size(shvw_dst),       // P2i Lab (shvw)
    .gpr_src_shift_size(shvw_src),
    .gpr_src_lo(shvw_src_lo),           // P2i Lab (shpack): the views behind them
    .gpr_src_hi(shvw_src_hi),
    .gpr_dst_lo(shvw_dst_lo),
    .gpr_dst_hi(shvw_dst_hi),
    .shpk_r2s(src_reg_sel_r[2]),
    .shpk_r2d(dst_reg_sel_r[2]),
    .immediate(instr.immediate),
    .sigma(sigma),
    .tmpb(tmpb),                        // (shcap: these, COUNTR and the immediate for the checks alone)
    .tmpc(tmpc),
    .tmpd(tmpd),
    .tmpe(tmpe),
    .opr_r(opr_r),
    .countr(countr),
    .data_size(shift_data_size),
    .result(shift_result),
    .setup_result(shift_setup_result),
    .setup_rest(shift_setup_rest),          // P2i Lab (sgrest)
    .setup_fill(shift_setup_fill),
    .bit_test_cf(shift_bit_test_cf),
    .count_nonzero(shift_count_nonzero),
    .flags_commit(sh_flags_commit),
    .flags_we_zsp(sh_flags_we_zsp),
    .flags_we_of(sh_flags_we_of),
    .flags_cf(sh_flags_cf),
    .flags_of(sh_flags_of),
    .flags_zf(sh_flags_zf),
    .flags_sf(sh_flags_sf),
    .flags_pf(sh_flags_pf),
    .flags_raw(sh_flags_raw),                   // P2i Lab (condlast)
    .flags_lanes(sh_flags_lanes)
);

mul_div mul_div_inst (
    .clk(clk),
    .reset_n(reset_n),
    .exec(exec),
    .instr_start(instr_start),
    .repeat_active(repeat_active),
    .aluop(aluop),
    .dest(dest),
    .op_size(op_size),
    .is_signed_mul(is_signed_mul),
`ifdef P2I_CORE_FAST
    .cnt(countr[4:0]),
    .div_dbl(div_dbl),
`endif
    .sigma(sigma),
    .tmpb(tmpb),
    .tmpd(tmpd),
    .dest_value(dest_value),
    .result(muldiv_result),
    .sigma_write(muldiv_sigma_write),
    .sigma_value(muldiv_sigma_value),
    .tmpb_write(muldiv_tmpb_write),
    .tmpb_value(muldiv_tmpb_value),
    .counter_early_exit(muldiv_counter_early_exit),
    .div_overflow(div_overflow),
    .div_overflow_ns(div_overflow_ns),
    .div_quotient_zero(muldiv_quotient_zero),
    .div_flags(muldiv_div_flags),
    .mul_flag_overflow(muldiv_flag_overflow),
`ifdef P2I_CORE_FAST
    .fmul_sigma_value(fmul_sigma_value),
`endif
    .imul_product_overflow(muldiv_imul_overflow)
);

endmodule

// P2i Lab (eafwd, eatwo, timing only, 2026-12-17): a base or index register's value for the address unit: the register with the
// writes on their way to it, by bytes: the delay slot's write, else an older instruction's (a plain load's or a deferred shift's).
// A byte that the first of them does not write is the register's own. The comparisons with the register's number, each of two
// registers, come last: one gate for a byte's enable and one that chooses (one enable each for the value and for the sum).
module ea_fwd (
    input  logic        valid,            // the address has this register
    input  logic        vc,               // P2i Lab (eavld): the same, for the register's own bits; valid is for the enables alone
    input  logic [2:0]  idx,
    input  logic [31:0] current,          // the register
    input  logic [31:0] cs,               // (easel) what stands in its place in the sum: the register, or something else, or nothing
    input  logic [31:0] cs1,              // (idxone) and two more parts of that (0 for the base)
    input  logic [31:0] cs2,
    input  logic        dly_live,         // the delay slot's write
    input  logic        own,              //   P2i Lab (slotown): the same for the sum
    input  logic [2:0]  dly_dst,
    input  logic [3:0]  dly_w,            //   {bytes 3-2, byte 1, byte 0, byte 1 from byte 0}
    input  logic [31:0] dlv,              //   its value, byte 1 chosen
    input  logic        ld_v,             // the older instruction's: (eapar) a plain load's (a whole register) or else a held shift's
    input  logic [2:0]  ld_ix,
    input  logic [2:0]  sh_ix,
    input  logic [2:0]  sh_w,             //   {bytes 3-2, byte 1, byte 0}
    input  logic        brk_two,
    input  logic [31:0] olv,              //   its value
    input  logic        hi0,              // (linsel) the sum has no bits 31:16
    input  logic        brk,              // broken versions (simulation)
    input  logic        brk_hi,
    input  logic        brk_v,            // (fwdown)
    output logic [31:0] value,
    output logic [31:0] sum
);
`Z486_KEEP_NODE wire eq_d = (dly_dst == idx);
`Z486_KEEP_NODE wire eq_dv = (dly_dst[2:1] == idx[2:1]) && ((dly_dst[0] == idx[0]) || brk_v);        // (fwdown) the same, for the value
`Z486_KEEP_NODE wire eq_l = (ld_ix == idx);
`Z486_KEEP_NODE wire eq_s = (sh_ix == idx);
`Z486_KEEP_NODE wire wa   = valid && dly_live && (dly_w[1] || dly_w[0]) && !brk;     // the delay slot's word writes some register
`Z486_KEEP_NODE wire [2:0] wd = {3{valid && dly_live}} & dly_w[3:1];                 // its bytes 3-2, 1 and 0
`Z486_KEEP_NODE wire       wl = valid && ld_v;                                        // the older write's: a load's (every byte),
`Z486_KEEP_NODE wire [2:0] ws = {3{valid && (!ld_v || brk_two)}} & sh_w;               //   a shift's
`Z486_KEEP_NODE wire wa_s = valid && own && (dly_w[1] || dly_w[0]) && !brk;          // (slotown) for the sum
`Z486_KEEP_NODE wire wl_s = valid && ld_v && !(hi0 && !brk_hi);
`Z486_KEEP_NODE wire ws_s = valid && (!ld_v || brk_two) && sh_w[2] && !(hi0 && !brk_hi);
`Z486_KEEP_NODE wire [2:0] kd_s = {eq_d && valid && own && dly_w[3] && !(hi0 && !brk_hi), {2{eq_d && valid && own}} & dly_w[2:1]};       // the enables: for the sum (linsel: bytes 3-2; slotown), for the value
`Z486_KEEP_NODE wire [2:0] ko_s = {3{!(eq_d && wa_s)}} & (({3{eq_l}} & {wl_s, wl, wl}) | ({3{eq_s}} & {ws_s, ws[1:0]}));
`Z486_KEEP_NODE wire [2:0] kd_v = {3{eq_dv}} & wd;
`Z486_KEEP_NODE wire [2:0] ko_v = {3{!(eq_dv && wa)}} & (({3{eq_l}} & {3{wl}}) | ({3{eq_s}} & ws));
wire [31:0] md_s = {{16{kd_s[2]}}, {8{kd_s[1]}}, {8{kd_s[0]}}};
wire [31:0] mo_s = {{16{ko_s[2]}}, {8{ko_s[1]}}, {8{ko_s[0]}}};
wire [31:0] md_v = {{16{kd_v[2]}}, {8{kd_v[1]}}, {8{kd_v[0]}}};
wire [31:0] mo_v = {{16{ko_v[2]}}, {8{ko_v[1]}}, {8{ko_v[0]}}};
`Z486_KEEP_NODE wire [31:0] c_v = {32{vc}} & current;
assign value = (md_v & dlv) | (~md_v & ((mo_v & olv) | (~mo_v & c_v)));
// (easel: one gate a bit: its five inputs are nodes of their own, and so is it; idxone: seven for the index)
`Z486_KEEP_NODE wire [31:0] sum_k = (md_s & dlv) | (~md_s & ((mo_s & olv) | (~mo_s & (cs | cs1 | cs2))));
assign sum   = sum_k;
endmodule
